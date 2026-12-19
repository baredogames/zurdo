import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'firebase_options.dart';
import 'screens/complete_profile_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/verify_email_screen.dart';
import 'services/compartir.dart';
import 'services/enlaces.dart';
import 'services/zurdo_service.dart';
import 'theme.dart';

Future<void> main() async {
  leerEnlaceInicial();
  WidgetsFlutterBinding.ensureInitialized();
  await cargarTema();
  // Borde a borde en todas las versiones de Android (en Android 15 es obligatorio):
  // las pantallas dejan sitio a las barras con AppBar, SafeArea y el padding de las listas.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
  ));
  escucharCompartidos();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const ZurdoApp());
}

class ZurdoApp extends StatefulWidget {
  const ZurdoApp({super.key});

  @override
  State<ZurdoApp> createState() => _ZurdoAppState();
}

class _ZurdoAppState extends State<ZurdoApp> {
  final _claro = buildZurdoTheme();
  final _oscuro = buildZurdoTheme(oscuro: true);

  @override
  void initState() {
    super.initState();
    temaElegido.addListener(_cambiarTema);
  }

  @override
  void dispose() {
    temaElegido.removeListener(_cambiarTema);
    super.dispose();
  }

  void _cambiarTema() => setState(() {});

  /// Los colores neutros (ZColors) se leen al construir cada pantalla: si cambia
  /// el tema, se vuelven a construir todas, también las que son const.
  void _redibujarTodo() {
    void marcar(Element e) {
      e.markNeedsBuild();
      e.visitChildren(marcar);
    }

    if (mounted) (context as Element).visitChildren(marcar);
  }

  @override
  Widget build(BuildContext context) {
    final modo = temaElegido.value;
    final oscuro = modo == ThemeMode.dark ||
        (modo == ThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    if (oscuro != ZColors.oscuro) {
      ZColors.oscuro = oscuro;
      WidgetsBinding.instance.addPostFrameCallback((_) => _redibujarTodo());
    }
    return MaterialApp(
      title: 'Zurdo',
      debugShowCheckedModeBanner: false,
      theme: _claro,
      darkTheme: _oscuro,
      themeMode: oscuro ? ThemeMode.dark : ThemeMode.light,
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
              decoration: BoxDecoration(
                color: ZColors.fondo,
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
      // Todas las direcciones (también /u/usuario) entran por la misma puerta; el
      // perfil del enlace lo abre después HomeScreen.
      onGenerateRoute: _ruta,
      onGenerateInitialRoutes: (direccion) => [_ruta(RouteSettings(name: direccion))],
    );
  }
}

Route<dynamic> _ruta(RouteSettings settings) => MaterialPageRoute<void>(
      // Conserva la dirección del perfil hasta que se abre; cualquier otra pasa a «/».
      settings: RouteSettings(name: perfilPendiente == null ? '/' : settings.name),
      builder: (_) => const _Puerta(),
    );

/// Ancho máximo de la app en pantallas grandes.
const double _anchoMax = 600;

const _cargando = Scaffold(body: Center(child: CircularProgressIndicator()));

/// Decide qué pantalla ver:
/// sin sesión → entrar; correo sin verificar → verificar;
/// sin perfil (primera vez con Google o X) → completar perfil; si no → inicio.
class _Puerta extends StatelessWidget {
  const _Puerta();

  @override
  Widget build(BuildContext context) {
    // userChanges() también avisa cuando se recarga el usuario (al verificar el correo).
    final service = ZurdoService.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: service.registering,
      builder: (context, registrando, _) => StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) return _cargando;
        final user = snap.data;
        // Mientras se crea la cuenta seguimos en la pantalla de registro, para
        // poder mostrar ahí el error si el @usuario ya existe.
        if (user == null || registrando) return const LoginScreen();
        if (ZurdoService.instance.needsVerification(user)) return const VerifyEmailScreen();
        return StreamBuilder(
          key: ValueKey(user.uid),
          stream: ZurdoService.instance.myProfileDoc(user.uid),
          builder: (context, perfil) {
            final doc = perfil.data;
            if (perfil.hasError) return const HomeScreen();
            if (doc == null) return _cargando;
            if (doc.exists) return const HomeScreen();
            // La caché local puede no tenerlo todavía: esperamos al servidor.
            if (doc.metadata.isFromCache) return _cargando;
            return const CompleteProfileScreen();
          },
        );
      },
      ),
    );
  }
}
