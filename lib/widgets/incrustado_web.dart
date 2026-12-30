import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Web: la publicación incrustada oficial de Instagram o Facebook en un iframe.
/// El iframe no recibe toques: los gestiona la tarjeta, y así no frena el scroll.
/// (El navegador no avisa de los fallos de carga, así que aquí [onError] no se usa.)
class PublicacionIncrustada extends StatelessWidget {
  const PublicacionIncrustada({super.key, required this.url, required this.onError});
  final String url;
  final VoidCallback onError;

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        tagName: 'iframe',
        onElementCreated: (element) {
          final iframe = element as web.HTMLIFrameElement;
          iframe.title = 'Publicación incrustada';
          iframe.tabIndex = -1;
          iframe.setAttribute('scrolling', 'no');
          iframe.style
            ..border = 'none'
            ..width = '100%'
            ..height = '100%'
            ..pointerEvents = 'none';
          iframe.src = url;
        },
      );
}
