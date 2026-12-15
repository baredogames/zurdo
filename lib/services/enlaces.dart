import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

/// Dirección pública de Zurdo que se añade al compartir fuera.
const zurdoWeb = 'https://zurdo-baredogames.web.app';

/// Enlace público al perfil de una persona: …/u/usuario
String enlacePerfil(String handle) => '$zurdoWeb/u/$handle';

/// El @usuario de un enlace de perfil, o null si la dirección no es de un perfil.
String? usuarioDeEnlace(Uri uri) {
  final partes = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (partes.length != 2 || partes.first != 'u') return null;
  final handle = partes.last.toLowerCase().replaceAll('@', '').trim();
  return RegExp(r'^[a-z0-9_]{3,15}$').hasMatch(handle) ? handle : null;
}

/// Perfil con el que se abrió la web. Se guarda hasta que la persona entra en su
/// cuenta (o la crea) y se abre una sola vez.
String? perfilPendiente;

/// Se llama al arrancar: direcciones sin «#» y lectura del enlace de perfil.
void leerEnlaceInicial() {
  if (!kIsWeb) return;
  usePathUrlStrategy();
  perfilPendiente = usuarioDeEnlace(Uri.base);
}

/// Deja la barra de direcciones en la portada, para que al recargar no se
/// vuelva a abrir el perfil del enlace.
void limpiarDireccion() {
  if (kIsWeb) SystemNavigator.routeInformationUpdated(uri: Uri.parse('/'), replace: true);
}
