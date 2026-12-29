# Insignias

Reconocen la participación en Zurdo. **No verifican la identidad de nadie**: para eso está
la [verificación de cuentas](VERIFICACION.md). Son cuadradas, de otros colores y sin ✔.

| Insignia | Quién la tiene | Cuándo se da |
|---|---|---|
| Colaborador | Quien aporta ideas | A mano, desde @zurdo |
| Pionero | Las primeras 500 personas registradas | Al registrarse |
| Popular | 100 «me gusta» recibidos en publicaciones y comentarios (los propios no cuentan) | Una vez al día |
| Conversador | 50 respuestas y comentarios escritos | Una vez al día |
| Nuevo | Cuentas de menos de 14 días | Al registrarse; desaparece sola |

Junto al nombre, en publicaciones, comentarios y citas, se ven todas en el orden de esta
tabla y se explican al tocarlas; en las listas de personas, solo la primera. En una cita solo
salen si la app ya ha leído el perfil de la persona citada (p. ej. porque también está en el
feed), para no gastar lecturas. Las ganadas no se pierden. Se pueden ocultar en Ajustes →
**Mostrar mis insignias**. Las cuentas oficiales no llevan.

## Dar la de Colaborador

Entrando con @zurdo: perfil de la persona → menú ⋮ → **Dar insignia de Colaborador**. En el
mismo sitio se quita. Lo comprueba el servidor: ninguna otra cuenta puede hacerlo.

## Usuarios que ya estaban registrados (una sola vez)

Hasta que se ejecuta este script de verdad, nadie recibe Pionero: reparte las plazas por
orden de registro entre las cuentas que existen. Antes tienen que estar desplegados los
índices (y terminados de crear) y las funciones.

1. Instala [gcloud](https://cloud.google.com/sdk/docs/install) si no lo tienes
   (`winget install Google.CloudSDK`), abre una terminal nueva e inicia sesión con una cuenta
   que tenga acceso al proyecto. No hace falta descargar ninguna clave:
   ```powershell
   gcloud auth application-default login
   gcloud auth application-default set-quota-project zurdo-baredogames
   ```
2. Prueba, sin escribir nada:
   ```powershell
   cd functions
   npm ci
   node herramientas/asignar-insignias.js --proyecto zurdo-baredogames
   ```
3. Revisa la lista. Si está bien, repite añadiendo `--escribir`.
4. Cierra la sesión, que queda guardada en el ordenador:
   `gcloud auth application-default revoke`

La prueba también gasta lecturas: unas 4 por usuario. El script se puede repetir: solo
añade lo que falta.
