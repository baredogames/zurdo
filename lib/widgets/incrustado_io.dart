import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Android: la publicación incrustada oficial de Instagram o Facebook en un WebView.
class PublicacionIncrustada extends StatefulWidget {
  const PublicacionIncrustada({super.key, required this.url, required this.onError});
  final String url;

  /// Se llama si no se puede cargar (por ejemplo, sin conexión).
  final VoidCallback onError;

  @override
  State<PublicacionIncrustada> createState() => _PublicacionIncrustadaState();
}

class _PublicacionIncrustadaState extends State<PublicacionIncrustada> {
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
