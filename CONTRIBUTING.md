# Cómo colaborar en Zurdo

¡Gracias por querer ayudar! Da igual si programas, diseñas, traduces o simplemente usas la app: todo suma.

## Formas de colaborar

1. **Probar la app** como tester → [TESTERS.md](TESTERS.md)
2. **Avisar de fallos** → abre un *Issue* con la plantilla "Fallo"
3. **Proponer ideas** → abre un *Issue* con la plantilla "Idea"
4. **Programar** → sigue los pasos de abajo
5. **Traducir** textos o mejorar la documentación

## Para programadores

1. Haz un *fork* del repositorio y clónalo.
2. Crea una rama descriptiva:
   `git checkout -b mejora/nombre-corto` o `git checkout -b arreglo/nombre-corto`
3. Configura tu propio proyecto Firebase de pruebas (ver README). **Nunca** uses claves de producción.
4. Antes de enviar:
   ```bash
   flutter analyze
   flutter test
   dart format .
   ```
5. Haz *commits* pequeños y claros, en español o inglés:
   `arreglo: el sorteo no guardaba la fecha`
6. Abre un *Pull Request* hacia `main` explicando qué cambia y por qué. Si toca la interfaz, añade una captura.

## Reglas importantes

- ❌ No subas nunca claves, contraseñas, `.jks`, `key.properties`, `google-services.json` ni `.env`.
- ❌ No añadas librerías nuevas sin comentarlo antes en un Issue.
- ✅ Respeta el estilo del código existente.
- ✅ Sé amable: aquí venimos a aprender y a hacer algo útil.

## Licencia de tu aportación (AGPL-3.0)

Este proyecto es software libre bajo **AGPL-3.0-or-later** con el permiso adicional de [EXCEPCION-AGPL.md](EXCEPCION-AGPL.md). Al enviar un Pull Request:

- Aceptas que tu código se publique bajo esa misma licencia y con ese permiso adicional.
- Aceptas que se incluya en la versión que baredogames publica en Google Play y en la web.
- Autorizas a baredogames (Enrique Miguélez Fernández) a publicar tu aportación también bajo otras licencias, incluidas licencias no libres, para poder financiar el proyecto. Tu aportación seguirá estando disponible bajo AGPL-3.0.
- Confirmas que el código es tuyo o que tienes derecho a aportarlo (no copies código con licencias incompatibles).

Si publicas tu propia versión modificada, o la ofreces a otras personas a través de internet, la AGPL te obliga a compartir su código fuente y a mantener esta licencia. El nombre y el logo son de baredogames: usa otros.

## Contacto

📧 galtec.electricidad@gmail.com · 🌐 baredogames.com
