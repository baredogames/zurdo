import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';

/// Verificar mi cuenta: gratis, como la de X antes de cobrar. Sirve para que se
/// sepa que la cuenta es de quien dice ser, no para dar más alcance.
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key});

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  final _service = ZurdoService.instance;
  late final _me = _service.user(_service.uid);
  late final _request = _service.myVerificationRequest();
  late Future<List<String>> _missing = _service.verificationMissing();

  final _reason = TextEditingController();
  final _links = TextEditingController();
  bool _sending = false;

  /// Tras un rechazo, la persona pulsa «Volver a solicitar» y ve el formulario.
  bool _retry = false;

  @override
  void dispose() {
    _reason.dispose();
    _links.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    try {
      await _service.requestVerification(
        reason: _reason.text,
        links: _links.text.split(RegExp(r'[\s,]+')).where((l) => l.isNotEmpty).toList(),
      );
      _retry = false;
      messenger.showSnackBar(const SnackBar(content: Text('Solicitud enviada. Te avisaremos.')));
    } on ZurdoException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo enviar: $e')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Verificar mi cuenta', style: zTitle(22))),
      body: StreamBuilder<Map<String, dynamic>?>(
        stream: _me,
        builder: (context, meSnap) => StreamBuilder<Map<String, dynamic>?>(
          stream: _request,
          builder: (context, reqSnap) {
            if (!meSnap.hasData && meSnap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final me = meSnap.data;
            final req = reqSnap.data;
            final status = req?['status'] as String?;
            // Android 15 dibuja de borde a borde: el final no debe quedar bajo la barra de navegación.
            final abajo = MediaQuery.paddingOf(context).bottom;
            return ListView(padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + abajo), children: [
              const _Explicacion(),
              const SizedBox(height: 20),
              if (ZurdoService.isVerified(me))
                const _Estado(
                  icon: VerifiedBadge(size: 40),
                  title: 'Tu cuenta está verificada',
                  text: 'Si cambias tu nombre perderás la insignia y tendrás que volver a pedirla.',
                )
              else if (status == 'pendiente')
                _Pendiente(code: req?['code'] as String? ?? _service.verificationCode)
              else if (status == 'rechazada' && !_retry)
                _Estado(
                  icon: const Icon(Icons.info_outline, size: 40, color: ZColors.rojo),
                  title: 'No hemos podido verificar tu cuenta',
                  text: (req?['note'] as String? ?? '').isEmpty
                      ? 'Revisa que el código esté en la bio de tu otra red y vuelve a intentarlo.'
                      : req!['note'] as String,
                  action: OutlinedButton(
                    onPressed: () => setState(() {
                      _retry = true;
                      _missing = _service.verificationMissing();
                    }),
                    child: const Text('Volver a solicitar'),
                  ),
                )
              else
                FutureBuilder<List<String>>(
                  future: _missing,
                  builder: (context, snap) {
                    if (snap.hasError) return Text('Error: ${snap.error}');
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    final faltan = snap.data!;
                    return faltan.isEmpty ? _formulario() : _Requisitos(faltan: faltan);
                  },
                ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _formulario() {
    final code = _service.verificationCode;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Solicitar la verificación', style: zTitle(18)),
      const SizedBox(height: 12),
      const Text('1. Pon este código en la bio de tu perfil en otra red (X, Instagram, TikTok...) '
          'o en tu web. Cuando te verifiquemos, ya lo puedes quitar.'),
      const SizedBox(height: 8),
      _Codigo(code: code),
      const SizedBox(height: 16),
      const Text('2. Pega los enlaces a esos perfiles (hasta 3).'),
      const SizedBox(height: 8),
      TextField(
        controller: _links,
        minLines: 1,
        maxLines: 3,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          hintText: 'x.com/tuusuario  instagram.com/tuusuario',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 16),
      const Text('3. Cuéntanos quién eres o por qué quieres la insignia.'),
      const SizedBox(height: 8),
      TextField(
        controller: _reason,
        minLines: 3,
        maxLines: 5,
        maxLength: 300,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _sending ? null : _send,
        child: _sending
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Enviar solicitud'),
      ),
    ]);
  }
}

class _Explicacion extends StatelessWidget {
  const _Explicacion();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: ZColors.crema, borderRadius: BorderRadius.circular(12)),
        child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          VerifiedBadge(size: 28),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'En Zurdo la verificación es gratis. La insignia dorada indica que la cuenta es '
              'de quien dice ser. No da más alcance ni privilegios: aquí no se paga por que te lean.',
              style: TextStyle(height: 1.35),
            ),
          ),
        ]),
      );
}

class _Requisitos extends StatelessWidget {
  const _Requisitos({required this.faltan});
  final List<String> faltan;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Antes de pedirla te falta:', style: zTitle(18)),
        const SizedBox(height: 8),
        for (final f in faltan)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.radio_button_unchecked, color: ZColors.gris),
            title: Text(f),
          ),
        const SizedBox(height: 8),
        Text('Cuando lo cumplas, vuelve aquí para enviar la solicitud.',
            style: TextStyle(color: ZColors.gris)),
      ]);
}

class _Pendiente extends StatelessWidget {
  const _Pendiente({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => _Estado(
        icon: Icon(Icons.hourglass_top, size: 40, color: ZColors.morado),
        title: 'Solicitud enviada',
        text: 'La revisaremos a mano y te avisaremos en «Avisos». Mientras tanto, deja este '
            'código en la bio de tu otra red:',
        extra: _Codigo(code: code),
        action: TextButton(
          onPressed: () => ZurdoService.instance.cancelVerificationRequest(),
          child: const Text('Retirar solicitud'),
        ),
      );
}

class _Estado extends StatelessWidget {
  const _Estado({required this.icon, required this.title, required this.text, this.extra, this.action});
  final Widget icon;
  final String title;
  final String text;
  final Widget? extra;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(children: [
        icon,
        const SizedBox(height: 12),
        Text(title, style: zTitle(20), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(text, textAlign: TextAlign.center, style: TextStyle(color: ZColors.gris)),
        if (extra != null) ...[const SizedBox(height: 12), extra!],
        if (action != null) ...[const SizedBox(height: 12), action!],
      ]);
}

class _Codigo extends StatelessWidget {
  const _Codigo({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Material(
        color: ZColors.crema,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            Clipboard.setData(ClipboardData(text: code));
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('Código copiado')));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SelectableText(code,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              Icon(Icons.copy, size: 18, color: ZColors.gris),
            ]),
          ),
        ),
      );
}
