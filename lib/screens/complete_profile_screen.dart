import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/acepto_normas.dart';
import '../widgets/zurdo_logo.dart';

/// Primera vez que se entra con Google o X: falta elegir nombre y @usuario.
class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _service = ZurdoService.instance;
  late final TextEditingController _name;
  late final TextEditingController _handle;
  bool _acepta = false;
  bool _cargando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    // Rellenamos con lo que nos da Google o X; se puede cambiar.
    _name = TextEditingController(text: user?.displayName ?? '');
    _handle = TextEditingController(text: _sugerirUsuario(user));
  }

  String _sugerirUsuario(User? user) {
    final base = (user?.email?.split('@').first ?? user?.displayName ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]'), '');
    return base.length > 15 ? base.substring(0, 15) : base;
  }

  @override
  void dispose() {
    _name.dispose();
    _handle.dispose();
    super.dispose();
  }

  Future<void> _crear() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      await _service.createProfile(name: _name.text, handle: _handle.text);
      // La pantalla de inicio aparece sola en cuanto existe el perfil.
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _cargando = false);
  }

  @override
  Widget build(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const ZurdoLogo(size: 90),
              const SizedBox(height: 16),
              Text('Bienvenido a Zurdo', style: zTitle(30), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              const TricolorBar(),
              const SizedBox(height: 16),
              Text(
                email == null
                    ? 'Elige cómo te verán los demás.'
                    : 'Has entrado como $email.\nElige cómo te verán los demás.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: ZColors.gris),
              ),
              const SizedBox(height: 24),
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
              const SizedBox(height: 8),
              AceptoNormas(value: _acepta, onChanged: (v) => setState(() => _acepta = v)),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: ZColors.rojo)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _cargando || !_acepta ? null : _crear,
                child: _cargando
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Crear mi perfil'),
              ),
              TextButton(
                onPressed: _cargando ? null : _service.cancelIncompleteSignUp,
                child: const Text('Cancelar', style: TextStyle(color: ZColors.gris)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
