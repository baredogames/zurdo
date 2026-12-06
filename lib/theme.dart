import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colores de la bandera de la República de 1936 + neutros.
class ZColors {
  static const rojo = Color(0xFFC8102E);
  static const rojoOscuro = Color(0xFF8E0B21);
  static const amarillo = Color(0xFFF2C200);
  static const amarilloOscuro = Color(0xFFD9A400);
  static const morado = Color(0xFF5B2A86);
  static const moradoOscuro = Color(0xFF3E1C5C);
  static const moradoClaro = Color(0xFF7E4BAA);
  static const tinta = Color(0xFF141413);
  static const gris = Color(0xFF6B6660);
  static const linea = Color(0xFFECE6DC);
  static const crema = Color(0xFFF4EFE6);
}

ThemeData buildZurdoTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: ZColors.rojo,
      primary: ZColors.rojo,
      secondary: ZColors.morado,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: Colors.white,
  );
  return base.copyWith(
    textTheme: GoogleFonts.interTextTheme(base.textTheme),
    dividerColor: ZColors.linea,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: ZColors.tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: ZColors.morado, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ZColors.rojo,
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
  );
}

TextStyle zTitle(double size, {Color color = ZColors.tinta}) =>
    GoogleFonts.spaceGrotesk(fontSize: size, fontWeight: FontWeight.w700, color: color);
