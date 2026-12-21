# Espacios (audio en directo con LiveKit)

Los Espacios son salas de audio en directo, al estilo de X Spaces. Funcionan en la web y en Android.

- Puede crearlos cualquier usuario con sesión iniciada (uno en directo a la vez por persona).
- El anfitrión da y quita la palabra (hasta 5 ponentes), silencia y saca a gente.
- Pueden escuchar hasta 50 personas, y pueden levantar la mano para pedir la palabra.
- No se graba nada.

El audio va por [LiveKit Cloud](https://cloud.livekit.io). Los tokens, la moderación y la limpieza de salas las hacen Cloud Functions en `europe-southwest1` ([functions/index.js](functions/index.js)). La única excepción es `revisarEspacios`, la tarea programada, que va en `europe-west1` porque Cloud Scheduler no está disponible en `europe-southwest1`.

## Límites del plan gratuito de LiveKit (Build)

El plan gratuito permite 100 conexiones simultáneas en todo el proyecto y 5.000 minutos al mes. Por eso:

- Cada Espacio admite como máximo 50 oyentes y 5 ponentes, además del anfitrión.
- Si un Espacio está lleno, o LiveKit rechaza la conexión por límite, la app avisa con «Este Espacio está lleno. Inténtalo más tarde.».
- Si LiveKit no responde, por ejemplo porque se agotó la cuota del mes, avisa con «Los Espacios no están disponibles ahora mismo. Vuelve pronto.». El resto de Zurdo sigue funcionando igual.
- Los oyentes que llevan 10 minutos con Zurdo en segundo plano salen solos del Espacio.
- Si el anfitrión lleva 5 minutos desconectado, el Espacio se cierra solo: lo comprueba `revisarEspacios` cada minuto. Si el anfitrión pulsa «Terminar», se cierra al momento.

## Puesta en marcha (una sola vez)

Requisitos: el proyecto de Firebase en el plan **Blaze**, que necesitan las Cloud Functions, Secret Manager y Cloud Scheduler, y un proyecto creado en LiveKit Cloud.

1. En LiveKit Cloud, ve a **Settings → Keys** y copia la URL (`wss://….livekit.cloud`), la API key y el API secret.
2. Guarda los tres valores como secretos de Firebase. Cada comando pide el valor; pégalo y pulsa Intro:
   ```
   firebase functions:secrets:set LIVEKIT_URL
   firebase functions:secrets:set LIVEKIT_API_KEY
   firebase functions:secrets:set LIVEKIT_API_SECRET
   ```
   Los secretos quedan en Secret Manager. No van en el código ni en GitHub.
3. Da permiso de Firestore a la cuenta de servicio con la que corren las funciones. El proyecto está en una organización que no da roles automáticos a las cuentas por defecto. Sin este paso, cada llamada falla con `PERMISSION_DENIED: Missing or insufficient permissions` y la app dice "Los Espacios no están disponibles ahora mismo".
   En la consola de Google Cloud, ve a **IAM → Conceder acceso**. Principal: `811949567720-compute@developer.gserviceaccount.com`. Rol: **Usuario de Cloud Datastore** (`roles/datastore.user`). Con gcloud:
   ```
   gcloud projects add-iam-policy-binding zurdo-baredogames --member=serviceAccount:811949567720-compute@developer.gserviceaccount.com --role=roles/datastore.user
   ```
4. Instala las dependencias de las funciones y despliega funciones, reglas e índices:
   ```
   cd functions
   npm install
   cd ..
   firebase deploy --only functions,firestore:rules,firestore:indexes
   ```
5. (Recomendado) En LiveKit Cloud, ve a **Settings → Webhooks** y añade la URL de `webhookLivekit`. Firebase la muestra al desplegar; tiene esta forma:
   `https://europe-southwest1-zurdo-baredogames.cloudfunctions.net/webhookLivekit`
   Con el webhook, el número de oyentes y la desconexión del anfitrión se actualizan al instante. Sin él, `revisarEspacios` lo hace cada minuto.

## Datos

En Firestore, cada Espacio es un documento `espacios/{id}` con estos campos:

| Campo | Contenido |
| --- | --- |
| `titulo` | Título del Espacio |
| `anfitrionId`, `anfitrionNombre`, `anfitrionHandle` | Datos del anfitrión |
| `estado` | `directo` o `terminado` |
| `creadoEn`, `terminadoEn` | Fechas de inicio y fin |
| `ponentes` | Uids con la palabra, sin contar al anfitrión |
| `manos` | Uids que piden la palabra |
| `expulsados` | Uids sacados del Espacio |
| `oyentes` | Número de oyentes conectados |
| `anfitrionFueraDesde` | Desde cuándo está desconectado el anfitrión |

Según las reglas, desde la app solo se puede leer y levantar o bajar la mano propia. Todo lo demás lo hacen las Cloud Functions.
