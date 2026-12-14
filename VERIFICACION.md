# Verificación de cuentas (gratis)

En Zurdo la verificación **no se paga**. La insignia dorada indica que la cuenta es de
quien dice ser; no da más alcance ni privilegios. La insignia morada sigue siendo solo
para las cuentas oficiales de Zurdo.

## Requisitos para pedirla

- Correo verificado (o entrar con Google o X).
- Foto de perfil y algo escrito en la bio.
- Cuenta con al menos 30 días.
- Al menos 5 publicaciones (esto lo comprueba la app; lo demás también las reglas de Firestore).

## Cómo la pide un usuario

Ajustes → **Verificar mi cuenta**:

1. Pone en la bio de otra red (X, Instagram, TikTok, su web...) el código que le da Zurdo
   (`zurdo-XXXXXX`, sale de su uid).
2. Pega hasta 3 enlaces a esos perfiles.
3. Explica en pocas palabras quién es o por qué la quiere.

Se guarda en `verificationRequests/{uid}` con `status: pendiente`.

## Cómo se revisa

Entrando con una cuenta oficial (por ejemplo @zurdo): Ajustes → **Solicitudes de verificación**.

- Abre los enlaces y comprueba que el código aparece en la bio.
- **Verificar**: pone `verified: true` y `verifiedName` en el perfil y le avisa en «Avisos».
- **Rechazar**: con un motivo que verá la persona; puede volver a pedirla.
- Para quitar la insignia: en su perfil, menú ⋮ → **Quitar verificación**.

Si la persona cambia su nombre, la insignia desaparece sola (solo se muestra si
`verifiedName` coincide con `name`) y tiene que pedirla otra vez, como en X.

## Despliegue

Las reglas cambian, así que hay que publicarlas además de la app:

```
firebase deploy --only firestore:rules
flutter build web && firebase deploy --only hosting
```
