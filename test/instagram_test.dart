import 'package:flutter_test/flutter_test.dart';
import 'package:zurdo/widgets/link_card.dart';

void main() {
  String? leer(String u) => LinkPreview.instagramEmbed(Uri.parse(u));
  const embed = 'https://www.instagram.com/p/fA9uwTtkSN/embed/';

  test('reconoce fotos y reels de Instagram', () {
    expect(leer('https://www.instagram.com/p/fA9uwTtkSN/?igsh=abc'), embed);
    expect(leer('https://instagram.com/reel/fA9uwTtkSN'), embed);
    expect(leer('https://www.instagram.com/reels/fA9uwTtkSN/'), embed);
    expect(leer('https://www.instagram.com/usuario/p/fA9uwTtkSN/'), embed);
  });

  test('ignora lo que no es una publicación', () {
    expect(leer('https://www.instagram.com/usuario/'), isNull);
    expect(leer('https://www.instagram.com/stories/usuario/123456/'), isNull);
    expect(leer('https://www.instagram.com/share/p/fA9uwTtkSN/'), isNull);
    expect(leer('https://www.instagram.com/reels/audio/123456/'), isNull);
    expect(leer('https://noesinstagram.com/p/fA9uwTtkSN/'), isNull);
  });
}
