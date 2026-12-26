# Zurdo 🖐️

> La red social libre que construimos entre todos. Publica mensajes cortos, sigue a otras personas, responde y comenta.

**Zurdo es software libre (AGPL-3.0) y no es solo una app: es nuestra red.** Cada persona que la prueba, propone una idea o mejora una línea de código la está construyendo. ¡Únete a la red de zurdos y zurdas!

Desarrollada por **baredogames** · Vigo (Galicia) · [baredogames.com](https://www.baredogames.com)

---

## 🙌 Cómo participar (no hace falta saber programar)

| Quiero… | Cómo |
|---|---|
| 🧪 **Probarla en Google Play** | 1) Únete al grupo: [groups.google.com/g/zurdo-testers](https://groups.google.com/g/zurdo-testers)<br>2) Activa la prueba e instálala: [play.google.com/apps/testing/com.baredogames.zurdo](https://play.google.com/apps/testing/com.baredogames.zurdo) |
| 📲 **Descargar el APK** | [Carpeta de Google Drive](https://drive.google.com/drive/folders/1tK8bGsy9CFSc_TFG22LX3gPsXtGzCmBv?usp=sharing) — ver [instrucciones](TESTERS.md#opción-b--instalar-el-apk-desde-google-drive) |
| 🐞 **Avisar de un fallo** | [Abrir un aviso de fallo](https://github.com/baredogames/zurdo/issues/new/choose) |
| 💡 **Proponer una idea** | [Abrir una propuesta](https://github.com/baredogames/zurdo/issues/new/choose) |
| 👩‍💻 **Programar** | Lee [CONTRIBUTING.md](CONTRIBUTING.md) y envía tu *pull request* |
| 📣 **Difundirla** | Comparte este repositorio y dale una ⭐ |

> **¿Por qué es tan importante ser tester?** Google exige que una app nueva tenga un mínimo de testers durante **14 días seguidos** antes de poder publicarla para todo el mundo. Cada tester acerca Zurdo a la Play Store. 💪

Más detalles en [TESTERS.md](TESTERS.md).

## ✨ Funciones

- Publicar mensajes cortos, con hasta 4 fotos **o un vídeo** (máx. 1 minuto / 60 MB) y un enlace
- **Editor de fotos** sencillo (texto, dibujo, recorte y deshacer), al publicar y al editar
- **Encuestas** de 2 a 4 opciones, con voto secreto y duración de 1, 3 o 7 días
- Mensajes privados entre personas que se siguen mutuamente, con texto y **fotos**
- Seguir a otras personas y ver su cronología («Para ti» y «Siguiendo»)
- Dar me gusta, comentar y **responder a otros comentarios** (también a respuestas de respuestas)
- Me gusta en comentarios y respuestas
- **Compartir** (como un retweet) publicaciones, comentarios y respuestas, con cita opcional
- Avisos cuando alguien te comenta, te responde o empieza a seguirte
- Buscar personas por su @usuario
- Perfil con foto (se cambia con el icono de la cámara), **foto de portada**, nombre y biografía
- **Ver a quién sigue cada persona y quién la sigue**, tocando los contadores de su perfil
- **Compartir tu perfil** en otras redes con un enlace propio (`zurdo-baredogames.web.app/u/usuario`)
- Bloquear usuarios y denunciar publicaciones
- **Insignias** de participación: Pionero, Nuevo, Conversador, Popular y Colaborador ([cómo funcionan](INSIGNIAS.md))
- Cuentas oficiales con insignia ✔ y publicación fijada
- Versión web: [zurdo-baredogames.web.app](https://zurdo-baredogames.web.app)
- Opción de **eliminar la cuenta** desde la app

## 🛠️ Tecnología

Flutter · Dart · Firebase (Auth, Firestore, Storage) · Android (iPhone en el futuro)

## 🚀 Compilar el proyecto

```bash
git clone https://github.com/baredogames/zurdo.git
cd zurdo
flutter pub get
```

Archivos que **no están en el repositorio** por seguridad y tendrás que crear tú:

| Archivo | Cómo obtenerlo |
|---|---|
| `android/app/google-services.json` y `lib/firebase_options.dart` | Crea tu propio proyecto Firebase de pruebas y ejecuta `flutterfire configure` |
| `android/key.properties` | Solo para compilar *release*; copia `android/key.properties.example` |

> Las reglas de seguridad están en `firestore.rules` (Firestore) y `storage.rules` (fotos). Si las cambias, explica el motivo en el *pull request*: protegen los datos de los usuarios.

En tu proyecto Firebase de pruebas activa también **Storage** (fotos de perfil y de publicaciones) **antes** de ejecutar `flutterfire configure`, y despliega las reglas con `firebase deploy --only firestore:rules,storage`.

**Cuentas oficiales:** una cuenta se vuelve oficial poniendo a mano `official: true` (booleano) en su documento `users/{uid}` desde la consola de Firebase. Desde la app nadie puede hacerlo. Las cuentas oficiales llevan insignia ✔, aparecen en «Siguiendo» de todo el mundo, los nuevos usuarios las siguen al registrarse y pueden fijar una publicación arriba de «Para ti».

```bash
flutter run
```

### Versión web (zurdo-baredogames.web.app)

```bash
flutter create --platforms=web .   # solo la primera vez: crea la carpeta web/
flutterfire configure              # marca android y web
flutter build web --release
firebase deploy --only hosting
```

## 🔒 Seguridad y privacidad

¿Has encontrado un fallo de seguridad o de privacidad? Lee [SECURITY.md](SECURITY.md) y **no** abras un aviso público.

Normas de uso, política de privacidad y eliminación de cuenta: [baredogames.com](https://www.baredogames.com)

## 📄 Licencia

Copyright © 2026 Enrique Miguélez Fernández (baredogames)

Este programa es software libre: puedes redistribuirlo y/o modificarlo bajo los términos de la **Licencia Pública General Affero de GNU versión 3** (AGPL-3.0) publicada por la Free Software Foundation, o (a tu elección) cualquier versión posterior. Se distribuye **sin ninguna garantía**. Consulta el archivo [`LICENSE`](LICENSE).

La AGPL añade una condición a la GPL: si ofreces una versión modificada de Zurdo a otras personas a través de internet (por ejemplo, como red social o web), tienes que ofrecerles también su código fuente.

Las versiones hasta la 1.2.0 se publicaron bajo GPL-3.0; a partir de esta versión, el proyecto se publica bajo AGPL-3.0.

**Excepción adicional (sección 7 de la AGPL-3.0):** se autoriza combinar este programa con las bibliotecas de Google Play Services y Firebase, y distribuir el resultado, aunque dichas bibliotecas no sean libres. Ver [`EXCEPCION-AGPL.md`](EXCEPCION-AGPL.md).

El **nombre "Zurdo", el logo y los iconos** son marca de baredogames y no se incluyen en la licencia: si publicas una versión modificada, usa otro nombre e icono.
