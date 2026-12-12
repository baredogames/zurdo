import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/zurdo_logo.dart';

/// Se muestra tras registrarse con correo hasta que se pulsa el enlace del correo.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> with WidgetsBindingObserver {
  final _service = ZurdoService.instance;
  Timer? _comprobar;
  Timer? _cuentaAtras;
  int _espera = 0;
  bool _cargando = false;
  String? _mensaje;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Comprobamos solos cada pocos segundos: al verificar, la app entra sin tocar nada.
    _comprobar = Timer.periodic(const Duration(seconds: 5), (_) => _service.checkVerified());
    _empezarEspera(); // el primer correo se acaba de enviar al registrarse
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver del correo a la app
    if (state == AppLifecycleState.resumed) _service.checkVerified();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _comprobar?.cancel();
    _cuentaAtras?.cancel();
    super.dispose();
  }

  void _empezarEspera() {
    _espera = 60;
    _cuentaAtras?.cancel();
    _cuentaAtras = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _espera--);
      if (_espera <= 0) t.cancel();
    });
  }

  Future<void> _reenviar() async {
    setState(() {
      _cargando = true;
      _mensaje = null;
    });
    try {
      await _service.sendVerificationEmail();
      _mensaje = 'Te hemos enviado otro correo.';
      _empezarEspera();
    } on FirebaseAuthException catch (e) {
      _mensaje = e.code == 'too-many-requests'
          ? 'Demasiados intentos. Espera un poco y vuelve a probar.'
          : 'No se pudo enviar: ${e.code}';
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _yaVerificado() async {
    setState(() {
      _cargando = true;
      _mensaje = null;
    });
    final ok = await _service.checkVerified();
    if (!mounted) return;
    setState(() {
      _cargando = false;
      if (!ok) _mensaje = 'Todavía no está verificado. Pulsa el enlace del correo.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const ZurdoLogo(size: 90),
              const SizedBox(height: 16),
              Text('Verifica tu correo', style: zTitle(30), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              const TricolorBar(),
              const SizedBox(height: 24),
              const Icon(Icons.mark_email_unread_outlined, size: 56, color: ZColors.morado),
              const SizedBox(height: 16),
              Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Te hemos enviado un enlace a\n'),
                  TextSpan(text: email, style: const TextStyle(fontWeight: FontWeight.bold)),
                  const TextSpan(
                      text: '\n\nPúlsalo para activar tu cuenta. Si no lo ves, mira en «Spam» '
                          'o «Promociones».'),
                ]),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
              if (_mensaje != null) ...[
                const SizedBox(height: 16),
                Text(_mensaje!, textAlign: TextAlign.center, style: const TextStyle(color: ZColors.morado)),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _cargando ? null : _yaVerificado,
                child: const Text('Ya lo he verificado'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _cargando || _espera > 0 ? null : _reenviar,
                child: Text(_espera > 0 ? 'Reenviar correo ($_espera s)' : 'Reenviar correo'),
              ),
              TextButton(
                onPressed: _service.signOut,
                child: const Text('Usar otra cuenta', style: TextStyle(color: ZColors.gris)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
