import 'package:flutter/material.dart';

import '../theme.dart';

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
    return LinkSource(h, Icons.link, ZColors.morado);
  }
}

/// Tarjeta de enlace: muestra de qué red es, la dirección y quién lo publicó.
class LinkCard extends StatelessWidget {
  const LinkCard({super.key, required this.url, this.credit, this.onTap, this.onRemove});
  final String url;
  final String? credit;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url) ?? Uri();
    final src = LinkSource.of(uri);
    final shown = '${uri.host.replaceFirst('www.', '')}${uri.path == '/' ? '' : uri.path}';
    final who = credit?.trim() ?? '';
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: ZColors.linea),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: src.color, borderRadius: BorderRadius.circular(10)),
              child: Icon(src.icon, color: Colors.white),
            ),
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
                    style: const TextStyle(color: ZColors.gris, fontSize: 13)),
              ]),
            ),
            if (onRemove != null)
              IconButton(onPressed: onRemove, icon: const Icon(Icons.close), tooltip: 'Quitar enlace')
            else
              const Icon(Icons.open_in_new, size: 18, color: ZColors.gris),
          ]),
        ),
      ),
    );
  }
}
