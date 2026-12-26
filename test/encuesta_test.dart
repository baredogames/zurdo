import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zurdo/models/encuesta.dart';
import 'package:zurdo/widgets/editor_encuesta.dart';
import 'package:zurdo/widgets/encuesta_card.dart';

void main() {
  test('los porcentajes suman 100', () {
    expect(porcentajes([1, 1, 1]), [34, 33, 33]);
    expect(porcentajes([2, 1]), [67, 33]);
    expect(porcentajes([0, 5]), [0, 100]);
    expect(porcentajes([0, 0]), [0, 0]);
  });

  test('tiempo restante', () {
    final a = DateTime(2026, 1, 1);
    expect(tiempoRestante(a.add(const Duration(days: 2, hours: 3)), ahora: a), 'Quedan 2 días');
    expect(tiempoRestante(a.add(const Duration(hours: 1, minutes: 5)), ahora: a), 'Queda 1 hora');
    expect(tiempoRestante(a.add(const Duration(seconds: 5)), ahora: a), 'Queda menos de 1 minuto');
    expect(tiempoRestante(a, ahora: a), 'Encuesta terminada');
  });

  test('una encuesta que no se entiende no rompe la publicación', () {
    final d = DateTime(2026);
    expect(Encuesta.fromMap(null, d), isNull);
    expect(Encuesta.fromMap({'opciones': ['a'], 'dias': 1}, d), isNull);
    expect(Encuesta.fromMap({'opciones': 'x', 'dias': 1}, d), isNull);
    expect(Encuesta.fromMap({'opciones': ['a', 'b'], 'dias': 3}, d)!.termina, d.add(const Duration(days: 3)));
  });

  test('validación al publicar', () {
    String? e(List<String> o) => EncuestaNueva(opciones: o, dias: 1).error;
    expect(e(['Sí', 'No']), isNull);
    expect(e(['Sí', ' ']), isNotNull);
    expect(e(['Sí', 'sí ']), 'Hay opciones repetidas');
  });

  final encuesta = Encuesta(
      opciones: const ['Café', 'Té'], dias: 3, termina: DateTime.now().add(const Duration(days: 2, hours: 1)));
  Widget app(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 300, child: w))));

  testWidgets('sin votar no se ven resultados; después, sí', (t) async {
    int? elegida;
    var votado = 0;
    await t.pumpWidget(app(StatefulBuilder(
      builder: (_, set) => EncuestaVista(
        encuesta: encuesta,
        estado: (miVoto: null, votos: null, terminada: false),
        elegida: elegida,
        alElegir: (i) => set(() => elegida = i),
        alVotar: () => votado++,
      ),
    )));
    expect(find.textContaining('%'), findsNothing);
    await t.tap(find.text('Votar'));
    expect(votado, 0, reason: 'primero hay que elegir');
    await t.tap(find.text('Té'));
    await t.pump();
    await t.tap(find.text('Votar'));
    expect([elegida, votado], [1, 1]);

    await t.pumpWidget(app(EncuestaVista(encuesta: encuesta, estado: (miVoto: 1, votos: [1, 3], terminada: false))));
    expect(find.text('25 %'), findsOneWidget);
    expect(find.text('75 %'), findsOneWidget);
    expect(find.text('4 votos · Quedan 2 días'), findsOneWidget);
    expect(find.text('Votar'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('editor: de 2 a 4 opciones y duración', (t) async {
    EncuestaNueva? e;
    await t.pumpWidget(app(EditorEncuesta(alCambiar: (x) => e = x, alQuitar: () {})));
    expect(find.byTooltip('Quitar opción 1'), findsNothing);
    await t.tap(find.text('Añadir opción'));
    await t.pump();
    await t.tap(find.text('Añadir opción'));
    await t.pump();
    expect(find.text('Añadir opción'), findsNothing);
    for (var i = 0; i < 4; i++) {
      await t.enterText(find.byType(TextField).at(i), 'op $i');
    }
    await t.tap(find.byTooltip('Quitar opción 2'));
    await t.pump();
    await t.ensureVisible(find.text('7 días'));
    await t.tap(find.text('7 días'));
    await t.pump();
    expect(e!.toMap(), {'opciones': ['op 0', 'op 2', 'op 3'], 'dias': 7});
    expect(e!.error, isNull);
    expect(t.takeException(), isNull);
  });
}
