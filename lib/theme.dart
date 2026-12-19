import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Colores de la bandera de la República de 1936 + neutros.
///
/// Los de la bandera son fijos. Los neutros (tinta, gris, línea, crema, fondo) y
/// el morado de los iconos cambian con el tema: dependen de [ZColors.oscuro],
/// que ajusta ZurdoApp antes de dibujar la app.
class ZColors {
  /// true mientras se ve el tema oscuro.
  static bool oscuro = false;

  static const rojo = Color(0xFFC8102E);
  static const rojoOscuro = Color(0xFF8E0B21);
  static const amarillo = Color(0xFFF2C200);
  static const amarilloOscuro = Color(0xFFD9A400);
  static const moradoClaro = Color(0xFF7E4BAA);
  static const moradoOscuro = Color(0xFF3E1C5C);

  /// Colores fijos del logo y la portada (no cambian con el tema).
  static const moradoMarca = Color(0xFF5B2A86);
  static const tintaMarca = Color(0xFF141413);
  static const cremaMarca = Color(0xFFF4EFE6);

  static Color get morado => oscuro ? const Color(0xFFB792DD) : moradoMarca;
  static Color get tinta => oscuro ? const Color(0xFFEDE8E0) : tintaMarca;
  static Color get gris => oscuro ? const Color(0xFFA8A29A) : const Color(0xFF6B6660);
  static Color get linea => oscuro ? const Color(0xFF34302B) : const Color(0xFFECE6DC);
  static Color get crema => oscuro ? const Color(0xFF26221E) : cremaMarca;

  /// Fondo de pantallas, barras y tarjetas.
  static Color get fondo => oscuro ? const Color(0xFF141311) : Colors.white;
}

/// Tema elegido en Ajustes (Claro / Oscuro / Sistema), guardado en el dispositivo.
final temaElegido = ValueNotifier<ThemeMode>(ThemeMode.system);
const _claveTema = 'tema';

Future<void> cargarTema() async {
  try {
    final p = await SharedPreferences.getInstance();
    temaElegido.value = ThemeMode.values.asNameMap()[p.getString(_claveTema)] ?? ThemeMode.system;
  } catch (_) {}
}

Future<void> guardarTema(ThemeMode modo) async {
  temaElegido.value = modo;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_claveTema, modo.name);
  } catch (_) {}
}

ThemeData buildZurdoTheme({bool oscuro = false}) {
  final antes = ZColors.oscuro;
  ZColors.oscuro = oscuro; // Para leer los neutros de este tema.
  final fondo = ZColors.fondo;
  final tinta = ZColors.tinta;
  final linea = ZColors.linea;
  final morado = ZColors.morado;
  ZColors.oscuro = antes;

  final base = ThemeData(
    useMaterial3: true,
    brightness: oscuro ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: ZColors.rojo,
      brightness: oscuro ? Brightness.dark : Brightness.light,
      primary: ZColors.rojo,
      onPrimary: Colors.white,
      secondary: morado,
      surface: fondo,
      onSurface: tinta,
    ),
    scaffoldBackgroundColor: fondo,
  );
  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme),
    dividerColor: linea,
    dividerTheme: DividerThemeData(color: linea),
    appBarTheme: AppBarTheme(
      backgroundColor: fondo,
      foregroundColor: tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: morado, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ZColors.rojo,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
  );
}

TextStyle zTitle(double size, {Color? color}) =>
    GoogleFonts.spaceGrotesk(fontSize: size, fontWeight: FontWeight.w700, color: color ?? ZColors.tinta);
