# Zurdo 🖐️

> Red social para compartir lo que piensas en mensajes cortos: publica, sigue a otras personas, responde y comenta.

<a href="https://play.google.com/store/apps/details?id=com.baredogames.zurdo"><img alt="Disponible en Google Play" height="60" src="https://play.google.com/intl/es/badges/static/images/badges/es_badge_web_generic.png"/></a>

Desarrollada por **baredogames** · Vigo (Galicia) · [baredogames.com](https://www.baredogames.com)

---

## 📱 Descargar

| Opción | Para quién | Enlace |
|---|---|---|
| Google Play | Todo el mundo (se actualiza sola) | [Play Store](https://play.google.com/store/apps/details?id=com.baredogames.zurdo) |
| Testers (beta) | Quien quiera probar novedades antes | [Unirse al test](ENLACE_TEST_PLAY) — ver [TESTERS.md](TESTERS.md) |
| APK directo | Móviles sin Google Play | [Google Drive](ENLACE_DRIVE) — ver [instrucciones](TESTERS.md#opción-b--instalar-el-apk-desde-google-drive) |

## ✨ Funciones

- Publicar mensajes cortos
- Seguir a otras personas y ver su cronología
- Responder, dar me gusta y compartir
- Perfil propio y opción de **eliminar la cuenta** desde la app

## 🛠️ Tecnología

Flutter · Dart · Firebase (Auth, Firestore, Storage) · Android (iPhone en el futuro)

## 🚀 Compilar el proyecto

```bash
git clone https://github.com/baredogames/zurdo.git
cd zurdo
flutter pub get
```

Archivos que **no están en el repositorio** y tendrás que crear tú:

| Archivo | Cómo obtenerlo |
|---|---|
| `android/app/google-services.json` y `lib/firebase_options.dart` | Crea tu propio proyecto Firebase de pruebas y ejecuta `flutterfire configure` |
| `android/key.properties` | Solo para compilar *release*; copia `key.properties.example` |

> Las reglas de seguridad de Firestore están en `firestore.rules`. Si las cambias, explica el motivo en el Pull Request: protegen los datos de los usuarios.

```bash
flutter run
```

## 🤝 Colaborar

Lee [CONTRIBUTING.md](CONTRIBUTING.md). Fallos de seguridad o de privacidad: [SECURITY.md](SECURITY.md) (no abras un issue público).

## 📜 Normas y privacidad

- Normas de uso: ENLACE_NORMAS
- Política de privacidad: ENLACE_PRIVACIDAD
- Eliminar cuenta: ENLACE_ELIMINAR_CUENTA

## 📄 Licencia

Copyright © 2026 Enrique Miguélez Fernández (baredogames)

Este programa es software libre: puedes redistribuirlo y/o modificarlo bajo los términos de la **Licencia Pública General GNU versión 3** (GPL-3.0) publicada por la Free Software Foundation, o (a tu elección) cualquier versión posterior. Se distribuye **sin ninguna garantía**. Consulta el archivo [`LICENSE`](LICENSE).

**Excepción adicional (sección 7 de la GPL-3.0):** como permiso adicional, se autoriza combinar este programa con las bibliotecas de Google Play Services y Firebase, y distribuir el resultado, aunque dichas bibliotecas no sean libres. Ver [`EXCEPCION-GPL.md`](EXCEPCION-GPL.md).

El **nombre "Zurdo", el logo y los iconos** son marca de baredogames y no se incluyen en la licencia: si publicas una versión modificada, usa otro nombre e icono.
