import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zurdo/models/insignia.dart';
import 'package:zurdo/theme.dart';
import 'package:zurdo/widgets/insignias.dart';

void main() {
  final ahora = DateTime(2026, 12, 26);
  List<Insignia> de(Map<String, dynamic>? u) => Insignia.de(u, ahora: ahora);

  test('perfiles antiguos, datos raros e insignias desconocidas', () {
    expect(de(null), isEmpty);
    expect(de({'name': 'Ana'}), isEmpty);
    expect(de({'insignias': 'pionero', 'nuevoHasta': 3}), isEmpty);
    expect(de({'insignias': ['futura', 'popular', 7]}), [Insignia.popular]);
    // «nuevo» solo depende de la fecha.
    expect(de({'insignias': ['nuevo']}), isEmpty);
  });

  test('orden: junto al nombre va la primera', () {
    expect(de({'insignias': ['conversador', 'pionero', 'colaborador']}),
        [Insignia.colaborador, Insignia.pionero, Insignia.conversador]);
  });

  test('Nuevo caduca solo', () {
    Map<String, dynamic> u(int dias) => {'nuevoHasta': Timestamp.fromDate(ahora.add(Duration(days: dias)))};
    expect(de(u(1)), [Insignia.nuevo]);
    expect(de(u(-1)), isEmpty);
  });

  test('ocultas o cuenta oficial: no se ve ninguna', () {
    expect(de({'insignias': ['pionero'], 'ocultarInsignias': true}), isEmpty);
    expect(de({'insignias': ['pionero'], 'official': true}), isEmpty);
  });

  test('no se parecen a la verificación', () {
    for (final i in Insignia.values) {
      expect(i.icono, isNot(Icons.verified));
      expect([ZColors.morado, ZColors.moradoMarca, ZColors.amarilloOscuro], isNot(contains(i.color)));
    }
  });

  testWidgets('una junto al nombre, todas en el perfil, y se explican al tocarlas', (t) async {
    final u = {'insignias': ['pionero', 'conversador']};
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Column(children: [Row(children: [InsigniaDePerfil(user: u)]), InsigniasPerfil(user: u)])),
    ));
    expect(find.descendant(of: find.byType(InsigniaDePerfil), matching: find.byType(IconoInsignia)), findsOneWidget);
    expect(find.text('Conversador'), findsOneWidget);
    await t.tap(find.text('Pionero'));
    await t.pumpAndSettle();
    expect(find.text(Insignia.pionero.explicacion), findsOneWidget);
    expect(find.textContaining('no significa que la cuenta esté verificada'), findsOneWidget);
  });
}
