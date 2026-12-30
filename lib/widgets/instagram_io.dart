import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Android: la publicación incrustada oficial de Instagram en un WebView.
class InstagramIncrustado extends StatefulWidget {
  const InstagramIncrustado({super.key, required this.url, required this.onError});
  final String url;

  /// Se llama si no se puede cargar (por ejemplo, sin conexión).
  final VoidCallback onError;

  @override
  State<InstagramIncrustado> createState() => _InstagramIncrustadoState();
}

class _InstagramIncrustadoState extends State<InstagramIncrustado> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setNavigationDelegate(NavigationDelegate(
        // Solo se muestra la publicación: nada de saltar a otras páginas.
        onNavigationRequest: (r) => !r.isMainFrame || r.url == widget.url
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
        onWebResourceError: (e) {
          if (mounted && e.isForMainFrame == true) widget.onError();
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);
}
