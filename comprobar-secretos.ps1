# comprobar-secretos.ps1
# Ejecuta esto en la carpeta del proyecto ANTES de cada "git push".
# Uso:  powershell -ExecutionPolicy Bypass -File .\comprobar-secretos.ps1

$prohibidos = @('*.jks','*.keystore','*.p12','key.properties','local.properties',
                'google-services.json','firebase_options.dart','.env','*adminsdk*.json',
                '*.apk','*.aab')

$enGit = git ls-files
$problemas = @()

foreach ($f in $enGit) {
    $nombre = Split-Path $f -Leaf
    foreach ($p in $prohibidos) {
        if ($nombre -like $p) { $problemas += "ARCHIVO PROHIBIDO: $f" }
    }
}

# Busca contraseñas o claves escritas a mano en el código
$patrones = 'storePassword\s*=\s*\S', 'keyPassword\s*=\s*\S', 'AIza[0-9A-Za-z_\-]{35}',
            '-----BEGIN (RSA |EC )?PRIVATE KEY-----', 'password\s*[:=]\s*["''][^"'']+["'']'
foreach ($f in $enGit) {
    if ((Test-Path $f) -and ((Get-Item $f).Length -lt 2MB)) {
        foreach ($pat in $patrones) {
            $m = Select-String -Path $f -Pattern $pat -ErrorAction SilentlyContinue
            if ($m) { $problemas += "POSIBLE SECRETO en ${f}:$($m[0].LineNumber)" }
        }
    }
}

if ($problemas.Count -eq 0) {
    Write-Host "OK: no se han encontrado secretos. Puedes hacer push." -ForegroundColor Green
} else {
    Write-Host "ATENCION, revisa esto antes de subir:" -ForegroundColor Red
    $problemas | Sort-Object -Unique | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
    Write-Host "`nPara sacar un archivo del repo sin borrarlo del disco:  git rm --cached RUTA"
    exit 1
}
