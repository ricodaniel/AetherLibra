# Compila AetherLibra para Windows y Android con el código Dart OFUSCADO y
# empaqueta el resultado en dist/. Uso (desde la raíz del proyecto):
#
#   powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
#   powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -Install   # además instala el APK por adb
#
# La ofuscación renombra clases y funciones dentro del binario para dificultar
# la ingeniería inversa del .exe/.apk. Los símbolos para leer trazas de error
# quedan en build/symbols/<versión> (carpeta ignorada por git): guárdalos,
# porque sin ellos los errores de una versión ofuscada no se pueden leer.
param([switch]$Install)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

$version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)
$symbols = "build\symbols\$version"
$dist = 'dist'
Write-Host "AetherLibra $version — compilación ofuscada" -ForegroundColor Cyan

New-Item -ItemType Directory -Force $symbols, $dist | Out-Null

flutter build windows --release --obfuscate --split-debug-info="$symbols\windows"
if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación de Windows' }

flutter build apk --release --obfuscate --split-debug-info="$symbols\android"
if ($LASTEXITCODE -ne 0) { throw 'Falló la compilación de Android' }

$win = "$dist\AetherLibra-$version-Windows"
if (Test-Path $win) { Remove-Item $win -Recurse -Force }
Copy-Item 'build\windows\x64\runner\Release' $win -Recurse
Rename-Item "$win\aether_libra.exe" 'AetherLibra.exe'
if (Test-Path "$win.zip") { Remove-Item "$win.zip" -Force }
Compress-Archive -Path "$win\*" -DestinationPath "$win.zip"

$apk = "$dist\AetherLibra-$version.apk"
Copy-Item 'build\app\outputs\flutter-apk\app-release.apk' $apk -Force

Write-Host "Listo:" -ForegroundColor Green
Get-Item "$win.zip", $apk | Select-Object Name, @{ n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } } | Format-Table -AutoSize

if ($Install) {
  adb install -r $apk
  if ($LASTEXITCODE -ne 0) { throw 'adb no pudo instalar el APK (¿celular conectado con depuración USB?)' }
}
