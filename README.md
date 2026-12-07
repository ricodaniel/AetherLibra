# AetherLibra

Lector documental 100 % offline para **Windows** y **Android** con sincronización P2P local (**AetherSync**) y la interfaz **Aether Canvas**.

- Formatos: PDF (pdfrx/PDFium), EPUB, TXT, Markdown, CBZ y PDF/EPUB/TXT/MD dentro de ZIP.
- *Zero-Loss Resume*: página, desplazamiento vertical y zoom exactos (debounce 150 ms + volcado en `paused`/`inactive`/cierre de ventana).
- Subrayado multicolor, notas, marcadores, TTS offline, Pomodoro, exportación `.xlsx` (4 pestañas) y `.md`.
- AetherSync: servidor Shelf en el puerto `47615` (con reserva hasta `47624` si está ocupado), emparejamiento por QR, código efímero, transferencia por streaming verificada con SHA-256 y fusión Last-Write-Wins determinista.

## Arquitectura

```
lib/
├── core/        constants · database · di · errors · isolates · lifecycle · theme · utils
├── features/
│   ├── library/          domain · data · presentation (Aether Canvas)
│   ├── reader/           domain · data · presentation (Zen HUD + motores PDF/texto/cómic)
│   ├── sync/             domain · data (Shelf server, cliente, QR) · presentation
│   └── analytics_export/ domain · data (XLSX OOXML, Markdown) · presentation
└── shared/widgets/
```

Trabajo pesado (SHA-256, ZIP/CBZ, parseo EPUB/MD/TXT, color dominante, generación XLSX, poda LRU de portadas) se ejecuta en `Isolate.run`.

## Comandos

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
flutter build windows --release
flutter build apk --release
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

## Notas técnicas

- Material se importa desde `package:material_ui` (Flutter ≥ 3.47).
- `excel` se sustituyó por un escritor OOXML propio (`xlsx_writer.dart`): `excel 4.0.6` fija `archive ^3`, incompatible con `pdfrx ≥ 3.2` (`archive ^4.7`); y `pdfrx 2.4.5` no compila con Dart 3.14.
- El APK release se firma con la clave de depuración (instalación directa por USB). Para publicar, configura una clave propia en `android/key.properties` (ignorado por Git).
