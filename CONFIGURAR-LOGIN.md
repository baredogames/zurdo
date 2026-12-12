# Configurar el inicio de sesión de Zurdo

El código ya permite entrar con **correo (verificado)**, **Google** y **X**.
Falta activarlo en las consolas. Hazlo con la cuenta baredogames@baredogames.com.

## 1. Correo y contraseña (ya activo)

- Firebase → Authentication → **Plantillas** → idioma **Español**.
- En «Verificación de correo» y «Restablecer contraseña», pon como remitente **Zurdo**.
- Quien se registra desde ahora no entra hasta pulsar el enlace del correo.
- **Las cuentas creadas antes del 12‑12‑2026 a las 16:00 siguen entrando como siempre.**
  En Ajustes les sale «Verificar mi correo» por si quieren hacerlo.
  La fecha está en `lib/services/zurdo_service.dart` (`kVerificacionDesde`) y en
  `firestore.rules` (`verificado()`). Si publicas otro día, cambia las dos.

## 2. Google

1. Firebase → Authentication → Método de inicio de sesión → **Google** → Habilitar
   (correo de asistencia: baredogames@baredogames.com).
2. Firebase → Configuración del proyecto → app Android `com.baredogames.zurdo` →
   **Agregar huella digital**. Añade SHA‑1 y SHA‑256 de:
   - la clave de depuración: `cd android` y `gradlew signingReport`
   - tu clave de subida: `keytool -list -v -keystore C:/proyectos/keys/zurdo-upload.jks`
   - la clave de **firma de apps de Google Play**: Play Console → Zurdo →
     Prueba y publica → Configuración → **Integridad de la app** → Firma de apps.
     Sin esta, Google no funciona en la versión que baja la gente de Play.
3. Vuelve a descargar **google-services.json** y cópialo en `android/app/`
   (o ejecuta `flutterfire configure`). Hace falta para que Android encuentre el
   «ID de cliente web».

## 3. X (Twitter)

1. Entra en https://developer.x.com con @quieroSerRojo y crea un proyecto y una app (plan Free).
2. En la app → **User authentication settings** → Set up:
   - Permisos: **Read**. Marca **Request email from users**.
   - Tipo: **Web App**.
   - Callback URI: `https://zurdo-baredogames.firebaseapp.com/__/auth/handler`
   - Website: `https://www.baredogames.com`
   - Términos: `https://baredogames.com/zurdo/normas` · Privacidad: `https://baredogames.com/zurdo/privacidad`
3. En **Keys and tokens** copia la **API Key** y el **API Key Secret** (las de *Consumer Keys*).
4. Firebase → Authentication → Método de inicio de sesión → **Twitter** → Habilitar y pega las dos claves.

Si alguien ya tiene cuenta con el mismo correo y entra con X, la app le pide
que entre como la primera vez (Firebase no deja dos cuentas con el mismo correo).

## 4. Instagram

Firebase no tiene «Entrar con Instagram» y Meta solo permite su inicio de sesión a
cuentas profesionales (empresa o creador), así que no se puede ofrecer a todo el mundo.
La alternativa parecida es **Facebook**, que Firebase sí admite.

## 5. Publicar

```
flutter pub get
firebase deploy --only firestore:rules
flutter build web
firebase deploy --only hosting
flutter build appbundle
```

La versión sube a **1.2.0 (código 6)** para Play Console.
