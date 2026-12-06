import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/zurdo_logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

// Cambia estas direcciones si publicas los textos en otra ruta.
const kNormasUrl = 'https://baredogames.com/zurdo/normas';
const kPrivacidadUrl = 'https://baredogames.com/zurdo/privacidad';

Future<void> abrirWeb(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

class _LoginScreenState extends State<LoginScreen> {
  bool _acepta = false;
  late final _tapNormas = TapGestureRecognizer()..onTap = () => abrirWeb(kNormasUrl);
  late final _tapPrivacidad = TapGestureRecognizer()..onTap = () => abrirWeb(kPrivacidadUrl);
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
    _tapNormas.dispose();
    _tapPrivacidad.dispose();
    super.dispose();
  }

  String _mensaje(String code) => switch (code) {
        'invalid-email' => 'El correo no es válido',
        'weak-password' => 'La contraseña debe tener al menos 6 caracteres',
        'email-already-in-use' => 'Ese correo ya tiene una cuenta',
        'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          'Correo o contraseña incorrectos',
        'too-many-requests' => 'Demasiados intentos. Prueba más tarde',
        _ => 'Error: $code',
      };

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
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Checkbox(
                      value: _acepta,
                      activeColor: ZColors.morado,
                      onChanged: (v) => setState(() => _acepta = v ?? false),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text.rich(
                          TextSpan(
                            style: const TextStyle(fontSize: 14, height: 1.4, color: ZColors.tinta),
                            children: [
                              const TextSpan(text: 'Tengo 14 años o más y acepto las '),
                              TextSpan(
                                text: 'normas de uso',
                                style: const TextStyle(
                                    color: ZColors.morado, decoration: TextDecoration.underline),
                                recognizer: _tapNormas,
                              ),
                              const TextSpan(text: ' y la '),
                              TextSpan(
                                text: 'política de privacidad',
                                style: const TextStyle(
                                    color: ZColors.morado, decoration: TextDecoration.underline),
                                recognizer: _tapPrivacidad,
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ]),
                ],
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
                      style: const TextStyle(color: ZColors.morado)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
