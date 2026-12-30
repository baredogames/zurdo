import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../theme.dart';
import 'instagram_io.dart' if (dart.library.js_interop) 'instagram_web.dart';

/// Red o web de donde viene un enlace, para mostrarlo bonito en la tarjeta.
class LinkSource {
  const LinkSource(this.name, this.icon, this.color);
  final String name;
  final IconData icon;
  final Color color;

  static LinkSource of(Uri uri) {
    final h = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|mobile)\.'), '');
    bool any(List<String> hosts) => hosts.any((x) => h == x || h.endsWith('.$x'));
    if (any(['x.com', 'twitter.com'])) return const LinkSource('X', Icons.alternate_email, Colors.black);
    if (any(['youtube.com', 'youtu.be'])) {
      return const LinkSource('YouTube', Icons.play_circle_fill, Color(0xFFFF0000));
    }
    if (any(['tiktok.com'])) return const LinkSource('TikTok', Icons.music_note, Colors.black);
    if (any(['instagram.com'])) return const LinkSource('Instagram', Icons.camera_alt, Color(0xFFC13584));
    if (any(['facebook.com', 'fb.watch'])) return const LinkSource('Facebook', Icons.facebook, Color(0xFF1877F2));
    if (any(['threads.net', 'threads.com'])) return const LinkSource('Threads', Icons.alternate_email, Colors.black);
    if (any(['bsky.app'])) return const LinkSource('Bluesky', Icons.cloud, Color(0xFF1185FE));
    if (any(['t.me', 'telegram.me'])) return const LinkSource('Telegram', Icons.send, Color(0xFF229ED9));
    if (any(['twitch.tv'])) return const LinkSource('Twitch', Icons.videocam, Color(0xFF9146FF));
    if (any(['spotify.com'])) return const LinkSource('Spotify', Icons.graphic_eq, Color(0xFF1DB954));
    // Mastodon y otras redes del fediverso suelen tener rutas tipo /@usuario
    if (uri.path.startsWith('/@')) return const LinkSource('Mastodon', Icons.forum, Color(0xFF6364FF));
    return LinkSource(h, Icons.link, ZColors.moradoMarca);
  }
}

/// Vista previa de un enlace: imagen, título y autor.
class LinkPreview {
  const LinkPreview({this.image, this.title, this.author, this.isVideo = false});
  final String? image;
  final String? title;
  final String? author;
  final bool isVideo;

  static final _cache = <String, Future<LinkPreview?>>{};

  /// Busca la vista previa una sola vez por enlace (se guarda en memoria).
  static Future<LinkPreview?> of(String url) => _cache.putIfAbsent(url, () => _load(url));

  /// Id de un vídeo de YouTube (watch?v=, youtu.be/, shorts/, live/, embed/).
  static String? youtubeId(Uri uri) {
    final h = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|music)\.'), '');
    String? id;
    if (h == 'youtu.be') {
      id = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
    } else if (h == 'youtube.com' || h.endsWith('.youtube.com')) {
      final seg = uri.pathSegments;
      if (seg.length >= 2 && ['shorts', 'live', 'embed'].contains(seg.first)) {
        id = seg[1];
      } else {
        id = uri.queryParameters['v'];
      }
    }
    return id != null && RegExp(r'^[\w-]{6,20}$').hasMatch(id) ? id : null;
  }

  /// Usuario e id de una publicación de X (x.com/usuario/status/123).
  static (String, String)? xStatus(Uri uri) {
    final h = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|mobile)\.'), '');
    if (h != 'x.com' && h != 'twitter.com') return null;
    final seg = uri.pathSegments;
    final i = seg.indexOf('status');
    if (i < 1 || i + 1 >= seg.length || !RegExp(r'^\d+$').hasMatch(seg[i + 1])) return null;
    return (seg[i - 1], seg[i + 1]);
  }

  /// Dirección de la publicación incrustada oficial de Instagram (fotos y reels), o
  /// null si el enlace no es de una publicación (perfiles, historias...).
  /// Instagram ya no da la miniatura a otras apps: esta es la forma de ver la imagen.
  static String? instagramEmbed(Uri uri) {
    final h = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
    if (h != 'instagram.com') return null;
    final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    const tipos = ['p', 'reel', 'reels', 'tv'];
    // /p/CODIGO o /usuario/p/CODIGO (los /share/... llevan otro código que no sirve)
    final i = seg.indexWhere(tipos.contains);
    if (i < 0 || i > 1 || i + 1 >= seg.length || seg.first == 'share') return null;
    final codigo = seg[i + 1];
    if (!RegExp(r'^[\w-]{5,60}$').hasMatch(codigo) || codigo == 'audio') return null;
    return 'https://www.instagram.com/p/$codigo/embed/';
  }

  static Future<LinkPreview?> _load(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    final yt = youtubeId(uri);
    if (yt != null) {
      // La miniatura siempre existe; el título se intenta pedir a noembed.com.
      final thumb = 'https://i.ytimg.com/vi/$yt/hqdefault.jpg';
      try {
        final r = await http
            .get(Uri.https('noembed.com', '/embed', {'url': 'https://www.youtube.com/watch?v=$yt'}))
            .timeout(const Duration(seconds: 6));
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        return LinkPreview(
            image: thumb, title: d['title'] as String?, author: d['author_name'] as String?, isVideo: true);
      } catch (_) {
        return LinkPreview(image: thumb, isVideo: true);
      }
    }

    final x = xStatus(uri);
    if (x != null) {
      // FxTwitter: servicio libre que da el texto y las fotos de una publicación de X.
      try {
        final r = await http
            .get(Uri.https('api.fxtwitter.com', '/${x.$1}/status/${x.$2}'))
            .timeout(const Duration(seconds: 6));
        if (r.statusCode != 200) return null;
        final t = (jsonDecode(r.body) as Map<String, dynamic>)['tweet'] as Map<String, dynamic>?;
        if (t == null) return null;
        final author = t['author'] as Map<String, dynamic>?;
        final media = t['media'] as Map<String, dynamic>?;
        final photos = media?['photos'] as List?;
        final videos = media?['videos'] as List?;
        String? image;
        var isVideo = false;
        if (photos != null && photos.isNotEmpty) {
          image = (photos.first as Map)['url'] as String?;
        } else if (videos != null && videos.isNotEmpty) {
          image = (videos.first as Map)['thumbnail_url'] as String?;
          isVideo = true;
        }
        final name = author?['name'] as String?;
        final handle = author?['screen_name'] as String?;
        return LinkPreview(
          image: image,
          title: (t['text'] as String?)?.trim(),
          author: name == null ? null : (handle == null ? name : '$name @$handle'),
          isVideo: isVideo,
        );
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}

/// Tarjeta de enlace. Con vista previa (YouTube, X, Instagram) muestra la imagen grande;
/// si no la hay, la tarjeta pequeña con la red de donde viene.
class LinkCard extends StatelessWidget {
  const LinkCard({super.key, required this.url, this.credit, this.onTap, this.onRemove});
  final String url;
  final String? credit;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    final instagram = uri == null ? null : LinkPreview.instagramEmbed(uri);
    if (instagram != null) {
      return _InstagramCard(
        key: ValueKey(instagram),
        embed: instagram,
        pie: _small(marco: false),
        alternativa: _small(),
        marco: (child) => _frame(child: child),
      );
    }
    return FutureBuilder<LinkPreview?>(
      future: LinkPreview.of(url),
      builder: (context, snap) {
        final p = snap.data;
        if (p == null || (p.image == null && p.title == null)) return _small();
        return _big(p);
      },
    );
  }

  Widget _frame({required Widget child}) => Material(
        color: ZColors.fondo,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: ZColors.linea),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: child),
      );

  Widget _badge(LinkSource src, {double size = 44}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: src.color, borderRadius: BorderRadius.circular(size / 4.4)),
        child: Icon(src.icon, color: Colors.white, size: size * 0.55),
      );

  Widget _big(LinkPreview p) {
    final uri = Uri.tryParse(url) ?? Uri();
    final src = LinkSource.of(uri);
    final who = credit?.trim() ?? '';
    return _frame(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (p.image != null)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              Image.network(
                p.image!,
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                fit: BoxFit.cover,
                cacheWidth: 900,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : Container(color: ZColors.linea),
                errorBuilder: (_, __, ___) => Container(color: ZColors.linea),
              ),
              if (p.isVideo)
                const Center(
                  child: CircleAvatar(
                    radius: 26,
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                  ),
                ),
              if (onRemove != null)
                Positioned(
                  top: 6,
                  right: 6,
                  child: IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: Colors.black54),
                    onPressed: onRemove,
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Quitar enlace',
                  ),
                ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _badge(src, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (p.title != null && p.title!.isNotEmpty)
                  Text(p.title!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, height: 1.3)),
                const SizedBox(height: 2),
                Text(
                  [
                    if (p.author != null) p.author!,
                    who.isEmpty ? src.name : '$who en ${src.name}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ZColors.gris, fontSize: 13),
                ),
              ]),
            ),
            if (onRemove != null && p.image == null)
              IconButton(onPressed: onRemove, icon: const Icon(Icons.close), tooltip: 'Quitar enlace'),
          ]),
        ),
      ]),
    );
  }

  Widget _small({bool marco = true}) {
    final uri = Uri.tryParse(url) ?? Uri();
    final src = LinkSource.of(uri);
    final shown = '${uri.host.replaceFirst('www.', '')}${uri.path == '/' ? '' : uri.path}';
    final who = credit?.trim() ?? '';
    final contenido = Padding(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        _badge(src),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              who.isEmpty ? 'Ver en ${src.name}' : '$who en ${src.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(shown,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: ZColors.gris, fontSize: 13)),
          ]),
        ),
        if (onRemove != null)
          IconButton(onPressed: onRemove, icon: const Icon(Icons.close), tooltip: 'Quitar enlace')
        else
          Icon(Icons.open_in_new, size: 18, color: ZColors.gris),
      ]),
    );
    return marco ? _frame(child: contenido) : contenido;
  }
}

/// Publicación de Instagram: la incrustada oficial (autor e imagen) y debajo la
/// fila con el enlace. Si no se puede cargar, queda la tarjeta pequeña.
class _InstagramCard extends StatefulWidget {
  const _InstagramCard({
    super.key,
    required this.embed,
    required this.pie,
    required this.alternativa,
    required this.marco,
  });
  final String embed;
  final Widget pie;
  final Widget alternativa;
  final Widget Function(Widget child) marco;

  @override
  State<_InstagramCard> createState() => _InstagramCardState();
}

class _InstagramCardState extends State<_InstagramCard> {
  static const _anchoMaximo = 420.0;
  static const _cabecera = 54.0; // foto y nombre del autor

  bool _fallo = false;

  @override
  Widget build(BuildContext context) {
    if (_fallo) return widget.alternativa;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _anchoMaximo),
        child: widget.marco(
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LayoutBuilder(
              builder: (_, c) => SizedBox(
                // Cabecera e imagen vertical 4:5, la más alta habitual en Instagram.
                height: _cabecera + c.maxWidth * 5 / 4,
                // Los toques van a la tarjeta, que abre el enlace.
                child: IgnorePointer(
                  child: InstagramIncrustado(
                    url: widget.embed,
                    onError: () => setState(() => _fallo = true),
                  ),
                ),
              ),
            ),
            widget.pie,
          ]),
        ),
      ),
    );
  }
}
