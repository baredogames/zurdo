import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Insignias de un perfil, de la que más pesa a la que menos. En publicaciones y
/// comentarios se ven todas en este orden; en las listas de personas, solo la primera.
/// Las da el servidor (functions/insignias.js).
///
/// No llevan la marca de verificación ni sus colores (morado y dorado), para que nadie
/// las confunda con una cuenta oficial o verificada.
enum Insignia {
  colaborador('Colaborador', Icons.lightbulb, Color(0xFF00796B),
      'Aporta ideas que ayudan a mejorar Zurdo. La da el equipo de @zurdo.'),
  pionero('Pionero', Icons.flag, Color(0xFFC2410C), 'Fue una de las primeras 500 personas en unirse a Zurdo.'),
  popular('Popular', Icons.local_fire_department, Color(0xFFBE185D),
      'Ha recibido 100 «me gusta» de otras personas.'),
  conversador('Conversador', Icons.forum, Color(0xFF1D4ED8), 'Ha escrito 50 respuestas y comentarios.'),
  nuevo('Nuevo', Icons.eco, Color(0xFF3F7D20), 'Se unió a Zurdo hace menos de 14 días. ¡Dale la bienvenida!');

  const Insignia(this.nombre, this.icono, this.color, this.explicacion);
  final String nombre;
  final IconData icono;
  final Color color;
  final String explicacion;

  /// Las que se ven de un perfil: ninguna si las oculta o si es una cuenta oficial.
  static List<Insignia> de(Map<String, dynamic>? u, {DateTime? ahora}) {
    if (u == null || u['ocultarInsignias'] == true || u['official'] == true) return const [];
    final dadas = u['insignias'];
    final hasta = u['nuevoHasta'];
    return [
      for (final i in values)
        if (i == nuevo
            ? hasta is Timestamp && hasta.toDate().isAfter(ahora ?? DateTime.now())
            : dadas is List && dadas.contains(i.name))
          i,
    ];
  }
}
