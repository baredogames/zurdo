import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Publicaciones de Instagram y Facebook dentro de Zurdo. Meta ya no da la miniatura a
/// otras apps, así que se usa la publicación incrustada oficial de cada red.

String _host(Uri uri) => uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|web|mbasic)\.'), '');
List<String> _partes(Uri uri) => uri.pathSegments.where((s) => s.isNotEmpty).toList();

/// Dirección para incrustar la publicación, o null si el enlace no es de una
/// publicación (perfiles, historias, grupos...) o es un enlace corto.
String? direccionIncrustada(Uri uri) => _instagram(uri) ?? _facebook(uri);

/// Enlaces de «compartir» (instagram.com/share/…, facebook.com/share/…, fb.watch/…): no
/// dicen de qué publicación son y hay que preguntarlo con [resolverEnlaceCorto].
bool esEnlaceCorto(Uri uri) {
  final h = _host(uri);
  final p = _partes(uri);
  if (h == 'fb.watch') return p.isNotEmpty;
  return (h == 'instagram.com' || h == 'facebook.com') && p.length >= 2 && p.first == 'share';
}

String? _instagram(Uri uri) {
  if (_host(uri) != 'instagram.com') return null;
  final p = _partes(uri);
  // /p/CODIGO o /usuario/p/CODIGO
  final i = p.indexWhere(const ['p', 'reel', 'reels', 'tv'].contains);
  if (i < 0 || i > 1 || i + 1 >= p.length || p.first == 'share') return null;
  final codigo = p[i + 1];
  if (!RegExp(r'^[\w-]{5,60}$').hasMatch(codigo) || codigo == 'audio') return null;
  return 'https://www.instagram.com/p/$codigo/embed/';
}

String? _facebook(Uri uri) {
  if (_host(uri) != 'facebook.com') return null;
  final p = _partes(uri);
  // Los grupos no se pueden incrustar.
  if (p.isEmpty || p.first == 'share' || p.first == 'groups') return null;
  final q = uri.queryParameters;
  final esPublicacion = switch (p.first) {
    'watch' => q.containsKey('v'),
    'photo' || 'photo.php' => q.containsKey('fbid'),
    'permalink.php' || 'story.php' => q.containsKey('story_fbid') && q.containsKey('id'),
    'reel' => p.length >= 2,
    _ => p.length >= 3 && const ['posts', 'photos', 'videos'].contains(p[1]),
  };
  if (!esPublicacion) return null;
  // Solo los parámetros que identifican la publicación, sin los de seguimiento.
  final utiles = {
    for (final k in const ['v', 'fbid', 'story_fbid', 'id'])
      if (q[k] != null) k: q[k]!,
  };
  final limpia = Uri.https('www.facebook.com', '/${p.join('/')}', utiles.isEmpty ? null : utiles);
  return Uri.https('www.facebook.com', '/plugins/post.php', {'href': '$limpia', 'show_text': 'true'}).toString();
}

final _resueltos = <String, Future<String?>>{};

/// Dirección para incrustar un enlace corto. La Cloud Function `enlaceReal` sigue la
/// redirección, porque el navegador no deja hacerlo desde la web. Se pregunta una sola
/// vez por enlace (se guarda en memoria); si falla, se puede volver a intentar
/// pasado un minuto.
Future<String?> resolverEnlaceCorto(String url) => _resueltos.putIfAbsent(url, () async {
      try {
        final r = await FirebaseFunctions.instanceFor(region: 'europe-southwest1')
            .httpsCallable('enlaceReal', options: HttpsCallableOptions(timeout: const Duration(seconds: 20)))
            .call<Map<String, dynamic>>({'url': url});
        final real = Uri.tryParse(r.data['url'] as String? ?? '');
        return real == null ? null : direccionIncrustada(real);
      } catch (e) {
        debugPrint('enlaceReal: $e');
        Future.delayed(const Duration(minutes: 1), () => _resueltos.remove(url));
        return null;
      }
    });
