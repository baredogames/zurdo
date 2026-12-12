import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';

// Cambia estas direcciones si publicas los textos en otra ruta.
const kNormasUrl = 'https://baredogames.com/zurdo/normas';
const kPrivacidadUrl = 'https://baredogames.com/zurdo/privacidad';

Future<void> abrirWeb(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Casilla «Tengo 14 años o más y acepto las normas…», con enlaces.
class AceptoNormas extends StatefulWidget {
  const AceptoNormas({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  State<AceptoNormas> createState() => _AceptoNormasState();
}

class _AceptoNormasState extends State<AceptoNormas> {
  late final _tapNormas = TapGestureRecognizer()..onTap = () => abrirWeb(kNormasUrl);
  late final _tapPrivacidad = TapGestureRecognizer()..onTap = () => abrirWeb(kPrivacidadUrl);

  @override
  void dispose() {
    _tapNormas.dispose();
    _tapPrivacidad.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const enlace = TextStyle(color: ZColors.morado, decoration: TextDecoration.underline);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Checkbox(
        value: widget.value,
        activeColor: ZColors.morado,
        onChanged: (v) => widget.onChanged(v ?? false),
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text.rich(
            TextSpan(
              style: const TextStyle(fontSize: 14, height: 1.4, color: ZColors.tinta),
              children: [
                const TextSpan(text: 'Tengo 14 años o más y acepto las '),
                TextSpan(text: 'normas de uso', style: enlace, recognizer: _tapNormas),
                const TextSpan(text: ' y la '),
                TextSpan(text: 'política de privacidad', style: enlace, recognizer: _tapPrivacidad),
                const TextSpan(text: '.'),
              ],
            ),
          ),
        ),
      ),
    ]);
  }
}
