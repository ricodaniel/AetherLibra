# AetherLibra

Lector de libros 100 % offline para **Windows** y **Android**. El celular y el PC se sincronizan por Wi-Fi con **AetherSync**, sin nube ni cuentas.

![Inicio en el PC](docs/screenshots/pc-inicio.png)

## Descargar

La última versión está en [Releases](https://github.com/ricodaniel/AetherLibra/releases/latest):

- **Windows:** [AetherLibra-1.1.6-Windows.zip](https://github.com/ricodaniel/AetherLibra/releases/download/v1.1.6/AetherLibra-1.1.6-Windows.zip). Descomprímelo y abre `AetherLibra.exe`.
- **Android:** [AetherLibra-1.1.6.apk](https://github.com/ricodaniel/AetherLibra/releases/download/v1.1.6/AetherLibra-1.1.6.apk). Para instalarlo, permite "orígenes desconocidos". Está firmado con una clave de depuración, no viene de Google Play.

## Funciones

- **Formatos:** PDF, EPUB, TXT, Markdown, CBZ y esos mismos formatos dentro de un ZIP.
- **Retoma exacta:** vuelve a la misma página, posición y zoom donde lo dejaste.
- **Subrayado y notas:** seleccionas texto, eliges "Subrayar" o "Nota" y se guarda en su página. Hay varios colores y marcadores.
- **Sincronización en tiempo real:** progreso, favoritos, subrayados y notas pasan del celular al PC y al revés. Los borrados también se sincronizan.
- **Biblioteca limpia:** se ve solo el nombre del libro, sin webs, códigos, ediciones ni ISBN del nombre del archivo.
- **Extras:** lectura en voz alta offline, Pomodoro y exportación a `.xlsx` y `.md`.

## Capturas

| Biblioteca | Lector con subrayados |
|---|---|
| ![Biblioteca](docs/screenshots/pc-biblioteca.png) | ![Lector](docs/screenshots/pc-lector.png) |

| Notas y subrayados | AetherSync |
|---|---|
| ![Notas](docs/screenshots/pc-notas.png) | ![AetherSync](docs/screenshots/pc-aethersync.png) |

| Celular: inicio | Celular: subrayados en varios colores | Celular: los mismos subrayados del PC |
|---|---|---|
| <img src="docs/screenshots/movil-inicio.png" width="260"> | <img src="docs/screenshots/movil-lector.png" width="260"> | <img src="docs/screenshots/movil-notas.png" width="260"> |

> El QR, el código de emparejamiento y la IP están ocultos en las capturas.

## AetherSync

1. El PC y el celular tienen que estar en la misma red Wi-Fi.
2. En el PC, abre **AetherSync** y activa "Este equipo como servidor".
3. En el celular, escanea el QR una sola vez. Desde entonces todo se actualiza solo.

- El servidor usa el puerto `47615`. Si otro programa lo ocupa, prueba hasta el `47624`.
- Solo acepta IPs privadas y un código de emparejamiento que se puede regenerar.
- Los libros transferidos se verifican con SHA-256 y los conflictos se resuelven con Last-Write-Wins.
- Si Windows pregunta por el Firewall, marca también "Redes públicas", o usa el botón "Permitir" de la app.

## Arquitectura

```
lib/
├── core/        constants · database · di · errors · isolates · lifecycle · theme · utils
├── features/
│   ├── library/          domain · data · presentation
│   ├── reader/           domain · data · presentation (motores PDF / texto / cómic)
│   ├── sync/             domain · data (servidor Shelf, cliente, QR) · presentation
│   └── analytics_export/ domain · data (XLSX, Markdown) · presentation
└── shared/widgets/
```

- Flutter + Riverpod, SQLite (WAL) con secuencia de cambios para la sincronización.
- Al abrir, la base de datos comprueba su integridad y reconstruye los índices dañados.
- El trabajo pesado (SHA-256, ZIP/CBZ, parseo, portadas, XLSX) corre en `Isolate.run`.

## Compilar

```powershell
flutter pub get
flutter analyze
flutter test
.\tool\build_release.ps1            # Windows + APK ofuscados en dist\
.\tool\build_release.ps1 -Install   # además instala el APK por USB (adb)
```

Las versiones de lanzamiento se compilan con `--obfuscate` y los símbolos se guardan aparte en `build\symbols\` (no se suben al repositorio).

## Licencia

Copyright © 2026 ricodaniel. **Todos los derechos reservados.**

El código se publica solo para que se pueda ver. No se permite copiarlo, modificarlo, distribuirlo ni usarlo para entrenar modelos de IA sin permiso por escrito. Consulta [LICENSE](LICENSE).
