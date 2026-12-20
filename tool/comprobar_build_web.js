// Comprobación previa al deploy de Hosting (predeploy en firebase.json).
// Si build/web está incompleto, Hosting responde index.html a las peticiones de
// los .json (por el rewrite "**") y la web sale en blanco. Mejor fallar aquí.
const fs = require('fs');
const path = require('path');

const raiz = path.join(__dirname, '..', 'build', 'web');
const necesarios = [
  'index.html',
  'main.dart.js',
  'flutter_bootstrap.js',
  'manifest.json',
  'favicon.png',
  'compartir-sw.js',
  'icons/Icon-192.png',
  'assets/AssetManifest.bin',
  'assets/AssetManifest.bin.json',
  'assets/FontManifest.json',
  'assets/fonts/MaterialIcons-Regular.otf',
];

const faltan = necesarios.filter((f) => !fs.existsSync(path.join(raiz, f)));
if (faltan.length) {
  console.error('build/web está incompleto. Faltan:\n  ' + faltan.join('\n  '));
  console.error('Borra build/web y vuelve a ejecutar: flutter build web --release');
  process.exit(1);
}
console.log('build/web completo.');
