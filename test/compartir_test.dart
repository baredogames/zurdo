import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:zurdo/services/compartir.dart';

void main() {
  test('el enlace del texto pasa a la tarjeta de enlace', () {
    final c = Compartido.desde(texto: 'Mira esto https://x.com/zurdo/status/1  de hoy');
    expect(c.texto, 'Mira esto de hoy');
    expect(c.enlace, 'https://x.com/zurdo/status/1');
  });

  test('solo un enlace: texto vacío', () {
    final c = Compartido.desde(texto: 'https://youtube.com/watch?v=abc');
    expect(c.texto, '');
    expect(c.enlace, 'https://youtube.com/watch?v=abc');
  });

  test('url aparte (web) y repetida en el texto', () {
    final c = Compartido.desde(texto: 'Noticia https://ejemplo.es/a', url: 'https://ejemplo.es/a');
    expect(c.texto, 'Noticia');
    expect(c.enlace, 'https://ejemplo.es/a');
  });

  test('el título solo se usa si no llega nada más', () {
    expect(Compartido.desde(titulo: 'Título', url: 'https://ejemplo.es').texto, '');
    expect(Compartido.desde(titulo: 'Título').texto, 'Título');
  });

  test('texto sin enlace y máximo de fotos', () {
    final fotos = List.generate(6, (i) => XFile('/tmp/$i.jpg'));
    final c = Compartido.desde(texto: ' Hola ', imagenes: fotos);
    expect(c.texto, 'Hola');
    expect(c.enlace, isNull);
    expect(c.imagenes.length, 4);
  });

  test('nada compartido', () {
    expect(Compartido.desde().vacio, isTrue);
  });
}
