import 'package:flutter_test/flutter_test.dart';
import 'package:zurdo/services/enlaces.dart';

void main() {
  String? leer(String u) => usuarioDeEnlace(Uri.parse(u));

  test('lee el usuario de un enlace de perfil', () {
    expect(leer(enlacePerfil('manuel_1')), 'manuel_1');
    expect(leer('$zurdoWeb/u/Manuel/?utm_source=x'), 'manuel');
    expect(leer('$zurdoWeb/u/@manuel'), 'manuel');
  });

  test('ignora las direcciones que no son de un perfil', () {
    expect(leer(zurdoWeb), isNull);
    expect(leer('$zurdoWeb/u/'), isNull);
    expect(leer('$zurdoWeb/u/ab'), isNull);
    expect(leer('$zurdoWeb/otra/manuel'), isNull);
    expect(leer('$zurdoWeb/u/manuel/mas'), isNull);
  });
}
