# Guardar y compartir fotos (v1.4.0)

## Qué añade
- Botón **Compartir en otras redes** (icono de compartir) en cada publicación: abre el menú del
  sistema (WhatsApp, Telegram, X, Instagram…) con el texto, el enlace y las fotos.
- En el menú «···»: **Guardar foto(s)** y **Copiar texto**.
- En el visor de fotos a pantalla completa: **Guardar** y **Compartir** la foto que se está viendo.
- Android guarda en la galería, álbum «Zurdo». La web descarga el archivo.
- Los vídeos no se alojan en Zurdo: se comparten con su enlace.

## Pasos una sola vez (para la web)
La web descarga las fotos de Firebase Storage, y para eso el bucket tiene que permitir CORS:

```
gcloud storage buckets update gs://zurdo-baredogames.firebasestorage.app --cors-file=cors.json
```

(Comprueba el nombre del bucket en Firebase Console › Storage; si empieza por `gs://zurdo-baredogames.appspot.com`, usa ese.)
Sin este paso, en la web el botón de compartir copia el texto y «Guardar» da error; en Android funciona igual.

## Compilar
```
flutter pub get
flutter build web && firebase deploy --only hosting
flutter build appbundle      # → Play, prueba cerrada (versión 1.4.0, código 8)
flutter build apk --release  # → release v1.4.0 de GitHub y Drive
```
