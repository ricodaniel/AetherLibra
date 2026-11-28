import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/constants/aether_metrics.dart';
import '../../../core/constants/network_constants.dart';
import '../../../core/di/providers.dart';
import '../../../core/utils/formatters.dart';
import '../data/aether_http_server.dart';
import '../data/qr_pairing_service.dart';
import 'sync_controllers.dart';

/// Hub AetherSync con un único sentido de conexión: el celular escanea el QR
/// que muestra el PC. Windows sólo actúa como servidor; Android sólo como
/// cliente por QR (sin introducción manual de IP/código).
class AetherSyncHubScreen extends ConsumerWidget {
  const AetherSyncHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme t = Theme.of(context).textTheme;
    final Widget card = Platform.isAndroid ? const _ClientCard() : const _ServerCard();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        return ListView(
          padding: EdgeInsets.fromLTRB(
              AetherMetrics.gutter, MediaQuery.paddingOf(context).top + 20, AetherMetrics.gutter, AetherMetrics.dockHeight + 48),
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(colors: <Color>[AetherColors.cyan, AetherColors.petrol]),
                    boxShadow: <BoxShadow>[BoxShadow(color: AetherColors.cyan.withValues(alpha: 0.35), blurRadius: 20)],
                  ),
                  child: const Icon(Icons.sync_alt_rounded, color: AetherColors.carbon),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('AetherSync', style: t.headlineMedium),
                      Text('Sincronización P2P 100 % local por Wi-Fi · sin nube ni cuentas', style: t.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: <Widget>[card, const SizedBox(height: 16), const _HowItWorks()],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.highlight = false});

  final Widget child;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AetherMetrics.medium,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AetherColors.tile,
        borderRadius: BorderRadius.circular(AetherMetrics.radiusL),
        border: Border.all(color: highlight ? AetherColors.cyan.withValues(alpha: 0.55) : AetherColors.stroke),
        boxShadow: highlight ? <BoxShadow>[BoxShadow(color: AetherColors.cyan.withValues(alpha: 0.12), blurRadius: 30)] : null,
      ),
      child: child,
    );
  }
}

// ------------------------------------------------------------------ Server

class _ServerCard extends ConsumerWidget {
  const _ServerCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ServerState s = ref.watch(syncServerProvider);
    final String name = ref.watch(appEnvironmentProvider).deviceName;
    final PairingInfo? pairing = s.pairing(name);
    return _Card(
      highlight: s.running,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.dns_rounded, color: AetherColors.cyan),
              const SizedBox(width: 10),
              const Expanded(child: Text('Este equipo como servidor', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              if (s.starting)
                const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Switch(
                  value: s.running,
                  onChanged: (bool v) =>
                      v ? ref.read(syncServerProvider.notifier).start() : ref.read(syncServerProvider.notifier).stop(),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            s.running
                ? 'Escanea el código desde AetherLibra en tu móvil (misma red Wi-Fi).'
                : 'Activa el servidor para que otros dispositivos de tu red local se sincronicen con esta biblioteca.',
            style: const TextStyle(color: AetherColors.textSecondary, height: 1.4),
          ),
          if (s.error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(s.error!, style: const TextStyle(color: AetherColors.danger)),
          ],
          if (s.running && pairing != null) ...<Widget>[
            const SizedBox(height: 18),
            Wrap(
              spacing: 22,
              runSpacing: 18,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                  child: QrImageView(
                    data: pairing.toPayload(),
                    size: 196,
                    gapless: true,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.circle, color: AetherColors.petrolDeep),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.circle, color: AetherColors.carbon),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Text('DIRECCIÓN', style: TextStyle(fontSize: 11, letterSpacing: 1.4, color: AetherColors.textMuted)),
                    SelectableText('${pairing.host}:${NetworkConstants.syncPort}',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    const Text('CÓDIGO', style: TextStyle(fontSize: 11, letterSpacing: 1.4, color: AetherColors.textMuted)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          QrPairingService.formatToken(pairing.token),
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: AetherColors.cyan, letterSpacing: 3),
                        ),
                        IconButton(
                          tooltip: 'Copiar',
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          onPressed: () => Clipboard.setData(ClipboardData(text: pairing.token)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('El código cambia cada vez que inicias el servidor.',
                        style: TextStyle(fontSize: 12, color: AetherColors.textMuted)),
                  ],
                ),
              ],
            ),
          ],
          if (s.events.isNotEmpty) ...<Widget>[
            const SizedBox(height: 18),
            const Text('Actividad', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final SyncServerEvent e in s.events.take(8))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${e.at.hour.toString().padLeft(2, '0')}:${e.at.minute.toString().padLeft(2, '0')}:${e.at.second.toString().padLeft(2, '0')}  ',
                      style: const TextStyle(fontSize: 12, color: AetherColors.textMuted, fontFeatures: <FontFeature>[FontFeature.tabularFigures()]),
                    ),
                    Expanded(
                      child: Text(e.message,
                          style: TextStyle(fontSize: 12, color: e.isError ? AetherColors.danger : AetherColors.textSecondary)),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Client

class _ClientCard extends ConsumerWidget {
  const _ClientCard();

  Future<void> _scan(BuildContext context, WidgetRef ref) async {
    final String? raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (BuildContext context) => const _QrScannerPage()),
    );
    if (raw == null) {
      return;
    }
    final PairingInfo? info = PairingInfo.tryParse(raw);
    if (info == null) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('El QR no es un código AetherSync válido')));
      }
      return;
    }
    await ref.read(syncClientControllerProvider.notifier).sync(info);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ClientState s = ref.watch(syncClientControllerProvider);
    return _Card(
      highlight: s.busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(Icons.qr_code_scanner_rounded, color: AetherColors.cyan),
              SizedBox(width: 10),
              Expanded(child: Text('Conectar con tu PC', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'En el PC abre AetherSync y activa el servidor. Luego escanea aquí el código QR que aparece en pantalla: '
            'se fusionan progreso, favoritos y notas, y se transfieren los libros que falten (verificados con SHA-256).',
            style: TextStyle(color: AetherColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: s.busy ? null : () => _scan(context, ref),
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('Escanear QR del PC'),
            ),
          ),
          if (s.busy && s.progress != null) ...<Widget>[
            const SizedBox(height: 16),
            Text(s.progress!.stage, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (s.progress!.detail.isNotEmpty)
              Text(s.progress!.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AetherColors.textSecondary)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: s.progress!.fraction, borderRadius: BorderRadius.circular(4)),
          ],
          if (s.result != null) ...<Widget>[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AetherColors.emerald.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
                border: Border.all(color: AetherColors.emerald.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.check_circle_rounded, color: AetherColors.emerald, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Sincronizado con ${s.result!.peerName}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Text(Formatters.relative(DateTime.now()), style: const TextStyle(fontSize: 12, color: AetherColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(s.result!.summary, style: const TextStyle(color: AetherColors.textSecondary)),
                  for (final String e in s.result!.errors.take(4))
                    Text('⚠ $e', style: const TextStyle(color: AetherColors.amber, fontSize: 12)),
                ],
              ),
            ),
          ],
          if (s.error != null) ...<Widget>[
            const SizedBox(height: 14),
            Text(s.error!, style: const TextStyle(color: AetherColors.danger)),
            const SizedBox(height: 4),
            const Text('Si reiniciaste el servidor en el PC, vuelve a escanear: el código cambia cada vez.',
                style: TextStyle(fontSize: 12, color: AetherColors.textMuted)),
          ],
        ],
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    const List<(IconData, String)> steps = <(IconData, String)>[
      (Icons.wifi_rounded, 'PC y celular en la misma red Wi-Fi (sin Internet).'),
      (Icons.qr_code_2_rounded, 'El PC muestra el QR; el celular lo escanea. La conexión siempre va del celular al PC.'),
      (Icons.lock_outline_rounded, 'El QR lleva un código efímero que cambia en cada inicio del servidor; sólo IPs privadas.'),
      (Icons.compare_arrows_rounded, 'Conflictos resueltos por Last-Write-Wins determinista (updated_at + SHA-256).'),
      (Icons.verified_outlined, 'Cada libro transferido se verifica con SHA-256 antes de registrarse.'),
    ];
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('Cómo funciona', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final (IconData icon, String text) in steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: <Widget>[
                  Icon(icon, size: 18, color: AetherColors.cyan),
                  const SizedBox(width: 12),
                  Expanded(child: Text(text, style: const TextStyle(color: AetherColors.textSecondary))),
                ],
              ),
            ),
          if (Platform.isWindows)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Si Windows pregunta por el Firewall al activar el servidor, permite el acceso en redes privadas.',
                style: TextStyle(fontSize: 12, color: AetherColors.amber),
              ),
            ),
        ],
      ),
    );
  }
}

/// Escáner QR a pantalla completa (Android).
class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  final MobileScannerController _ctrl = MobileScannerController(formats: <BarcodeFormat>[BarcodeFormat.qrCode]);
  bool _done = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('Escanea el QR de AetherSync')),
      extendBodyBehindAppBar: true,
      body: Stack(
        children: <Widget>[
          MobileScanner(
            controller: _ctrl,
            onDetect: (BarcodeCapture capture) {
              if (_done) {
                return;
              }
              for (final Barcode b in capture.barcodes) {
                final String? v = b.rawValue;
                if (v != null && v.startsWith('${NetworkConstants.pairingScheme}://')) {
                  _done = true;
                  HapticFeedback.mediumImpact();
                  Navigator.of(context).pop(v);
                  return;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: AetherColors.cyan, width: 3),
                boxShadow: <BoxShadow>[BoxShadow(color: AetherColors.cyan.withValues(alpha: 0.4), blurRadius: 30)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
