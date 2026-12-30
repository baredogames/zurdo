import 'package:flutter_test/flutter_test.dart';
import 'package:zurdo/services/incrustar.dart';

void main() {
  String? leer(String u) => direccionIncrustada(Uri.parse(u));
  String? fb(String u) {
    final e = leer(u);
    return e == null ? null : Uri.parse(e).queryParameters['href'];
  }

  const embed = 'https://www.instagram.com/p/fA9uwTtkSN/embed/';

  test('reconoce fotos y reels de Instagram', () {
    expect(leer('https://www.instagram.com/p/fA9uwTtkSN/?igsh=abc'), embed);
    expect(leer('https://instagram.com/reel/fA9uwTtkSN'), embed);
    expect(leer('https://www.instagram.com/reels/fA9uwTtkSN/'), embed);
    expect(leer('https://www.instagram.com/usuario/p/fA9uwTtkSN/'), embed);
  });

  test('ignora lo que no es una publicación de Instagram', () {
    expect(leer('https://www.instagram.com/usuario/'), isNull);
    expect(leer('https://www.instagram.com/stories/usuario/123456/'), isNull);
    expect(leer('https://www.instagram.com/reels/audio/123456/'), isNull);
    expect(leer('https://noesinstagram.com/p/fA9uwTtkSN/'), isNull);
  });

  test('reconoce publicaciones de Facebook y quita el seguimiento', () {
    expect(fb('https://m.facebook.com/NASA/posts/123?mibextid=x'), 'https://www.facebook.com/NASA/posts/123');
    expect(fb('https://www.facebook.com/reel/123/?fs=e'), 'https://www.facebook.com/reel/123');
    expect(fb('https://www.facebook.com/watch/?v=123&ref=x'), 'https://www.facebook.com/watch?v=123');
    expect(fb('https://www.facebook.com/photo/?fbid=1&set=a.2'), 'https://www.facebook.com/photo?fbid=1');
    expect(fb('https://www.facebook.com/permalink.php?story_fbid=1&id=2'),
        'https://www.facebook.com/permalink.php?story_fbid=1&id=2');
  });

  test('ignora perfiles y grupos de Facebook', () {
    expect(leer('https://www.facebook.com/NASA'), isNull);
    expect(leer('https://www.facebook.com/groups/1/posts/2/'), isNull);
    expect(leer('https://www.facebook.com/watch/'), isNull);
  });

  test('distingue los enlaces cortos', () {
    for (final u in [
      'https://www.instagram.com/share/FhjTObLax',
      'https://www.instagram.com/share/p/FhjTObLax/',
      'https://www.facebook.com/share/p/abc/',
      'https://fb.watch/abc/',
    ]) {
      expect(esEnlaceCorto(Uri.parse(u)), isTrue, reason: u);
      expect(leer(u), isNull, reason: u);
    }
    expect(esEnlaceCorto(Uri.parse('https://www.instagram.com/p/fA9uwTtkSN/')), isFalse);
  });
}
