import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const ZurdoApp());
}

class ZurdoApp extends StatelessWidget {
  const ZurdoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zurdo',
      debugShowCheckedModeBanner: false,
      theme: buildZurdoTheme(),
      // En pantallas anchas (la web en un PC) la app se ve centrada con ancho de
      // móvil, como X; si no, las fotos y vistas previas salen enormes.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        if (mq.size.width <= _anchoMax) return child!;
        return ColoredBox(
          color: ZColors.crema,
          child: Center(
            child: Container(
              width: _anchoMax,
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border.symmetric(vertical: BorderSide(color: ZColors.linea)),
              ),
              child: MediaQuery(
                data: mq.copyWith(size: Size(_anchoMax, mq.size.height)),
                child: child!,
              ),
            ),
          ),
        );
      },
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return snap.data == null ? const LoginScreen() : const HomeScreen();
        },
      ),
    );
  }
}

/// Ancho máximo de la app en pantallas grandes.
const double _anchoMax = 600;
