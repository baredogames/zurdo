import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zurdo/models/edicion_foto.dart';
import 'package:zurdo/screens/editor_foto_screen.dart';
import 'package:zurdo/services/foto_editada.dart';

/// Foto lisa verde de [w]x[h].
Uint8List _verde(int w, int h) =>
    img.encodePng(img.fill(img.Image(width: w, height: h), color: img.ColorRgb8(0, 160, 0)));

void main() {
  group('EdicionFoto', () {
    late EdicionFoto ed;
    setUp(() => ed = EdicionFoto(const Size(400, 200)));

    test('deshacer vuelve paso a paso a la foto original', () {
      ed.empezarTrazo(const Offset(1, 1), color: Colors.red, grosor: 4);
      ed.seguirTrazo(const Offset(5, 5));
      final id = ed.ponerTexto('hola', centro: const Offset(50, 50), color: Colors.white, tam: 20);
      ed.recortar(const Rect.fromLTWH(0, 0, 200, 200));
      expect(ed.actual.recorte.width, 200);
      ed.deshacer();
      expect(ed.actual.recorte.width, 400);
      expect(ed.texto(id), isNotNull);
      ed.deshacer();
      expect(ed.texto(id), isNull);
      expect((ed.actual.capas.single as Trazo).puntos, hasLength(2));
      ed.deshacer();
      expect(ed.cambiada, isFalse);
      ed.deshacer();
      expect(ed.actual.capas, isEmpty);
    });

    test('arrastrar un texto es un solo paso y no sale de la foto', () {
      final id = ed.ponerTexto('hola', centro: const Offset(50, 50), color: Colors.white, tam: 20);
      ed.cambiarTexto(id, centro: const Offset(60, 60));
      ed.cambiarTexto(id, centro: const Offset(900, -20), mismoPaso: true);
      expect(ed.texto(id)!.centro, const Offset(400, 0));
      ed.deshacer();
      expect(ed.texto(id)!.centro, const Offset(50, 50));
    });

    test('el recorte no se sale de la foto y uno igual no cuenta', () {
      ed.recortar(const Rect.fromLTWH(0, 0, 400, 200));
      expect(ed.cambiada, isFalse);
      ed.recortar(const Rect.fromLTWH(300, 100, 400, 400));
      expect(ed.actual.recorte, const Rect.fromLTRB(300, 100, 400, 200));
    });
  });

  testWidgets('exporta un JPG recortado y con el dibujo en su sitio', (tester) async {
    await tester.runAsync(() async {
      final foto = await abrirFoto(_verde(400, 200));
      final ed = EdicionFoto(const Size(400, 200))
        ..empezarTrazo(const Offset(300, 100), color: const Color(0xFFFF0000), grosor: 40)
        ..recortar(const Rect.fromLTWH(200, 0, 200, 200));
      final jpg = await exportarFoto(foto, ed.actual);
      expect(jpg.take(2), [0xFF, 0xD8]);
      final r = img.decodeJpg(jpg)!;
      expect([r.width, r.height], [200, 200]);
      final centro = r.getPixel(100, 100), esquina = r.getPixel(5, 5);
      expect(centro.r, greaterThan(200));
      expect(centro.g, lessThan(60));
      expect(esquina.g, greaterThan(120));
      expect(esquina.r, lessThan(60));
    });
  });

  testWidgets('las fotos muy grandes se abren reducidas a 1600', (tester) async {
    await tester.runAsync(() async {
      final foto = await abrirFoto(_verde(3200, 800));
      expect([foto.width, foto.height], [1600, 400]);
    });
  });

  testWidgets('editor: escribir, dibujar, recortar, deshacer y guardar', (tester) async {
    // Un móvil estrecho.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Uint8List? resultado;
    var cerrado = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            resultado = await editarFoto(context, _verde(400, 400));
            cerrado = true;
          },
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    final lienzo = find.byKey(const ValueKey('lienzo'));
    // La foto se abre fuera del reloj simulado de las pruebas.
    for (var i = 0; i < 100 && lienzo.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(lienzo, findsOneWidget);
    await tester.pumpAndSettle();
    final deshacer = find.widgetWithIcon(IconButton, Icons.undo);
    bool puedeDeshacer() => tester.widget<IconButton>(deshacer).onPressed != null;
    expect(puedeDeshacer(), isFalse);

    // Texto: tocar, escribir y arrastrar.
    await tester.tap(lienzo);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hola');
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(puedeDeshacer(), isTrue);
    await tester.drag(lienzo, const Offset(40, 60));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing, reason: 'arrastrar no abre el diálogo');

    // Dibujar.
    await tester.tap(find.text('Dibujar'));
    await tester.pumpAndSettle();
    await tester.drag(lienzo, const Offset(-60, 30));
    await tester.pumpAndSettle();

    // Recortar desde la esquina superior izquierda (la foto ocupa 320 de ancho).
    await tester.tap(find.text('Recortar'));
    await tester.pumpAndSettle();
    final centro = tester.getCenter(lienzo);
    await tester.dragFrom(centro - const Offset(158, 158), const Offset(160, 160));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Recortar'));
    await tester.pumpAndSettle();

    // Salir con cambios pregunta antes.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('¿Descartar los cambios?'), findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Listo'));
    for (var i = 0; i < 100 && !cerrado; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(cerrado, isTrue);
    final r = img.decodeJpg(resultado!)!;
    expect(r.width, closeTo(200, 6));
    expect(r.height, closeTo(200, 6));
  });
}
