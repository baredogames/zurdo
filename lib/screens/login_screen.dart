import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../services/compartir.dart';
import '../services/enlaces.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/acepto_normas.dart';
import '../widgets/zurdo_logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _acepta = false;
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  final _handle = TextEditingController();
  bool _registro = false;
  bool _cargando = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _pass, _name, _handle]) {
      c.dispose();
    }
    super.dispose();
  }

  String _mensaje(String code) => switch (code) {
        'invalid-email' => 'El correo no es válido',
        'weak-password' => 'La contraseña debe tener al menos 6 caracteres',
        'email-already-in-use' => 'Ese correo ya tiene una cuenta',
        'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          'Correo o contraseña incorrectos',
        'too-many-requests' => 'Demasiados intentos. Prueba más tarde',
        'user-disabled' => 'Esta cuenta está desactivada',
        'account-exists-with-different-credential' =>
          'Ya tienes una cuenta con ese correo. Entra como lo hiciste la primera vez '
              '(con correo y contraseña o con Google)',
        'operation-not-allowed' => 'Esta forma de entrar todavía no está activada',
        'network-request-failed' => 'Sin conexión. Revisa internet y vuelve a probar',
        _ => 'Error: $code',
      };

  bool _cancelado(String code) =>
      code == 'popup-closed-by-user' ||
      code == 'cancelled-popup-request' ||
      code == 'web-context-canceled' ||
      code == 'canceled';

  /// Entrar con Google o X. Si es la primera vez, luego se pide nombre y @usuario.
  Future<void> _conProveedor(Future<void> Function() entrar) async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await entrar();
    } on FirebaseAuthException catch (e) {
      debugPrint('Login: FirebaseAuthException ${e.code}: ${e.message}');
      if (!_cancelado(e.code)) _error = _mensaje(e.code);
    } on GoogleSignInException catch (e) {
      // En Android, un fallo de configuración (huella SHA, cliente OAuth…) también
      // llega como "canceled": se enseña siempre, con el detalle de Google.
      debugPrint('Login: GoogleSignInException ${e.code.name}: ${e.description}');
      final detalle = (e.description ?? '').trim();
      _error = e.code == GoogleSignInExceptionCode.canceled
          ? 'No se completó el inicio de sesión con Google'
              '${detalle.isEmpty ? '' : ' ($detalle)'}. Si elegiste una cuenta, inténtalo de nuevo.'
          : 'No se pudo entrar con Google (${e.code.name})${detalle.isEmpty ? '' : ': $detalle'}';
    } catch (e) {
      debugPrint('Login: error al entrar: $e');
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _olvideContrasena() async {
    final email = TextEditingController(text: _email.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Recuperar contraseña'),
        content: TextField(
          controller: email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Correo electrónico'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Enviar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ZurdoService.instance.sendPasswordReset(email.text);
      messenger.showSnackBar(const SnackBar(
          content: Text('Si hay una cuenta con ese correo, te llegará un enlace para cambiar la contraseña.')));
    } on FirebaseAuthException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_mensaje(e.code))));
    }
  }

  Future<void> _enviar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      if (_registro) {
        await ZurdoService.instance.signUp(
          email: _email.text,
          password: _pass.text,
          name: _name.text,
          handle: _handle.text,
        );
      } else {
        await ZurdoService.instance.signIn(_email.text, _pass.text);
      }
    } on FirebaseAuthException catch (e) {
      _error = _mensaje(e.code);
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const ZurdoLogo(size: 120),
                const SizedBox(height: 8),
                Text('Zurdo', style: zTitle(48)),
                const SizedBox(height: 8),
                const TricolorBar(),
                // Llegó con un enlace de perfil: se abrirá en cuanto entre.
                if (perfilPendiente != null) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Entra o crea tu cuenta para ver el perfil de @$perfilPendiente',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ],
                // Llegó con algo compartido desde otra app: se abrirá el editor al entrar.
                ValueListenableBuilder<Compartido?>(
                  valueListenable: compartidoPendiente,
                  builder: (context, c, _) => c == null
                      ? const SizedBox.shrink()
                      : const Padding(
                          padding: EdgeInsets.only(top: 20),
                          child: Text(
                            'Entra o crea tu cuenta para publicar lo que has compartido',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                        ),
                ),
                const SizedBox(height: 32),
                if (_registro) ...[
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _handle,
                    decoration: const InputDecoration(labelText: 'Usuario', prefixText: '@'),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Correo electrónico'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Contraseña'),
                  onSubmitted: (_) => _enviar(),
                ),
                if (_registro) ...[
                  const SizedBox(height: 8),
                  AceptoNormas(value: _acepta, onChanged: (v) => setState(() => _acepta = v)),
                ] else
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _cargando ? null : _olvideContrasena,
                      child: Text('¿Has olvidado la contraseña?',
                          style: TextStyle(color: ZColors.gris)),
                    ),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: ZColors.rojo)),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _cargando || (_registro && !_acepta) ? null : _enviar,
                  child: _cargando
                      ? const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_registro ? 'Crear cuenta' : 'Entrar'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _registro = !_registro;
                    _acepta = false;
                    _error = null;
                  }),
                  child: Text(_registro ? 'Ya tengo cuenta' : 'Crear una cuenta nueva',
                      style: TextStyle(color: ZColors.morado)),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text('o', style: TextStyle(color: ZColors.gris)),
                  ),
                  Expanded(child: Divider()),
                ]),
                const SizedBox(height: 16),
                _BotonProveedor(
                  letra: 'G',
                  texto: 'Continuar con Google',
                  onPressed: _cargando
                      ? null
                      : () => _conProveedor(ZurdoService.instance.signInWithGoogle),
                ),
                const SizedBox(height: 12),
                _BotonProveedor(
                  letra: '𝕏',
                  texto: 'Continuar con X',
                  onPressed:
                      _cargando ? null : () => _conProveedor(ZurdoService.instance.signInWithX),
                ),
                const SizedBox(height: 12),
                Text(
                  'Si entras con Google o X por primera vez, después eliges tu nombre y tu @usuario.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: ZColors.gris),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BotonProveedor extends StatelessWidget {
  const _BotonProveedor({required this.letra, required this.texto, required this.onPressed});

  final String letra;
  final String texto;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14),
          foregroundColor: ZColors.tinta,
          side: BorderSide(color: ZColors.linea, width: 1.5),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(letra, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          Text(texto, style: const TextStyle(fontSize: 15)),
        ]),
      ),
    );
  }
}
