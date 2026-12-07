import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/network_constants.dart';
import '../../../core/database/settings_store.dart';
import '../../../core/di/providers.dart';
import '../../../core/errors/failures.dart';
import '../../../core/lifecycle/lifecycle_coordinator.dart';
import '../data/aether_http_server.dart';
import '../data/aether_sync_client.dart';
import '../data/live_sync_engine.dart';
import '../data/qr_pairing_service.dart';
import '../data/windows_firewall.dart';

final class ServerState {
  const ServerState({
    this.running = false,
    this.starting = false,
    this.ip,
    this.port = NetworkConstants.syncPort,
    this.token,
    this.events = const <SyncServerEvent>[],
    this.liveClients = const <String, DateTime>{},
    this.firewallOk = true,
    this.error,
  });

  final bool running;
  final bool starting;
  final String? ip;

  /// Puerto realmente en uso (el QR lo lleva, así el celular siempre acierta).
  final int port;
  final String? token;
  final List<SyncServerEvent> events;

  /// Celulares sincronizando en vivo → último contacto.
  final Map<String, DateTime> liveClients;

  /// `false` en Windows si falta la regla de entrada del Firewall.
  final bool firewallOk;
  final String? error;

  PairingInfo? pairing(String name) =>
      (ip == null || token == null) ? null : PairingInfo(host: ip!, port: port, token: token!, name: name);

  ServerState copyWith({
    bool? running,
    bool? starting,
    String? ip,
    int? port,
    String? token,
    List<SyncServerEvent>? events,
    Map<String, DateTime>? liveClients,
    bool? firewallOk,
    String? error,
  }) =>
      ServerState(
        running: running ?? this.running,
        starting: starting ?? this.starting,
        ip: ip ?? this.ip,
        port: port ?? this.port,
        token: token ?? this.token,
        events: events ?? this.events,
        liveClients: liveClients ?? this.liveClients,
        firewallOk: firewallOk ?? this.firewallOk,
        error: error,
      );
}

/// Ciclo de vida del nodo servidor AetherSync (PC).
///
/// El código de emparejamiento es **persistente**: el celular lo escanea una
/// vez y sigue sincronizando en vivo aunque se reinicie el PC. Si el servidor
/// estaba activo, se vuelve a iniciar solo al abrir AetherLibra.
final class SyncServerController extends Notifier<ServerState> {
  AetherHttpServer? _server;
  StreamSubscription<SyncServerEvent>? _sub;
  Timer? _clientsTimer;

  @override
  ServerState build() {
    ref.onDispose(() {
      _clientsTimer?.cancel();
      unawaited(_sub?.cancel());
      unawaited(_server?.dispose());
    });
    return const ServerState();
  }

  /// Arranque automático si el usuario lo dejó activo la última vez.
  Future<void> startIfEnabled() async {
    final String? flag = await ref.read(settingsProvider).get(SettingsStore.serverAutostartKey);
    if (flag == '1') {
      await start(remember: false);
    }
  }

  Future<String> _persistentToken() async {
    final String? saved = await ref.read(settingsProvider).get(SettingsStore.serverTokenKey);
    if (saved != null && saved.length == 8) {
      return saved;
    }
    final String token = QrPairingService.generateToken();
    await ref.read(settingsProvider).set(SettingsStore.serverTokenKey, token);
    return token;
  }

  Future<void> start({bool remember = true}) async {
    if (state.running || state.starting) {
      return;
    }
    state = state.copyWith(starting: true);
    try {
      final String? ip = await ref.read(pairingServiceProvider).localIp();
      final String token = await _persistentToken();
      final AetherHttpServer server = await _bindVerified(token, ip);
      _server = server;
      _sub = server.events.listen(_addEvent);
      if (remember) {
        await ref.read(settingsProvider).set(SettingsStore.serverAutostartKey, '1');
      }
      state = ServerState(
        running: true,
        ip: ip ?? '127.0.0.1',
        port: server.port,
        token: token,
        events: state.events,
        firewallOk: await WindowsFirewall.hasRule(),
      );
      _clientsTimer?.cancel();
      _clientsTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final AetherHttpServer? s = _server;
        if (s != null) {
          state = state.copyWith(liveClients: s.liveClients);
        }
      });
    } on Object catch (e) {
      state = ServerState(error: e is Failure ? e.message : 'No se pudo iniciar el servidor: $e', events: state.events);
    }
  }

  void _addEvent(SyncServerEvent e) {
    final List<SyncServerEvent> next = <SyncServerEvent>[e, ...state.events];
    state = state.copyWith(events: next.length > 60 ? next.sublist(0, 60) : next);
  }

  /// Enlaza el servidor en el primer puerto libre **y propio**: tras el
  /// `bind` se comprueba por la IP de la LAN que responde AetherLibra y no
  /// otro programa. El puerto elegido se recuerda para que el celular ya
  /// emparejado lo siga encontrando tras reiniciar el PC.
  Future<AetherHttpServer> _bindVerified(String token, String? ip) async {
    final SettingsStore settings = ref.read(settingsProvider);
    final int? saved = int.tryParse(await settings.get(SettingsStore.serverPortKey) ?? '');
    final List<int> ports = <int>[
      if (saved != null && NetworkConstants.isSyncPort(saved)) saved,
      for (final int p in NetworkConstants.syncPorts)
        if (p != saved) p,
    ];
    for (final int port in ports) {
      final AetherHttpServer server =
          AetherHttpServer(service: ref.read(syncServiceProvider), token: token, port: port);
      try {
        await server.start();
      } on SocketException {
        await server.dispose();
        _addEvent(SyncServerEvent('Puerto $port ocupado; probando el siguiente', isError: true));
        continue;
      }
      if (ip != null && await server.answersOn(ip) == false) {
        await server.dispose();
        _addEvent(SyncServerEvent('Otro programa responde en $ip:$port; probando el siguiente', isError: true));
        continue;
      }
      if (saved != port) {
        await settings.set(SettingsStore.serverPortKey, '$port');
      }
      _addEvent(SyncServerEvent('Servidor AetherSync activo en ${ip ?? 'localhost'}:$port'));
      return server;
    }
    throw const SyncFailure('Todos los puertos de AetherSync están ocupados por otros programas. '
        'Cierra el programa que los usa e inténtalo de nuevo.');
  }

  /// Crea la regla del Firewall de Windows (pide permiso de administrador).
  Future<void> allowFirewall() async {
    final bool ok = await WindowsFirewall.allow();
    _addEvent(ok
        ? SyncServerEvent('Firewall de Windows: acceso permitido en la red local')
        : SyncServerEvent('No se creó la regla del Firewall (permiso cancelado)', isError: true));
    state = state.copyWith(firewallOk: ok || await WindowsFirewall.hasRule());
  }

  Future<void> stop() async {
    _clientsTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _server?.dispose();
    _server = null;
    await ref.read(settingsProvider).set(SettingsStore.serverAutostartKey, '0');
    state = ServerState(events: state.events);
  }

  /// Revoca el código actual: los celulares emparejados deberán re-escanear.
  Future<void> regenerateToken() async {
    await ref.read(settingsProvider).set(SettingsStore.serverTokenKey, QrPairingService.generateToken());
    if (state.running) {
      _clientsTimer?.cancel();
      await _sub?.cancel();
      await _server?.dispose();
      _server = null;
      state = ServerState(events: state.events);
      await start();
    }
  }
}

final NotifierProvider<SyncServerController, ServerState> syncServerProvider =
    NotifierProvider<SyncServerController, ServerState>(SyncServerController.new);

final class ClientState {
  const ClientState({this.busy = false, this.progress, this.result, this.error, this.lastServer});

  final bool busy;
  final SyncProgress? progress;
  final SyncResult? result;
  final String? error;
  final PairingInfo? lastServer;
}

/// Sincronización como cliente (típicamente Android → PC).
final class SyncClientController extends Notifier<ClientState> {
  @override
  ClientState build() {
    unawaited(_loadLast());
    return const ClientState();
  }

  Future<void> _loadLast() async {
    final String? raw = await ref.read(settingsProvider).get(SettingsStore.lastServerKey);
    if (raw == null) {
      return;
    }
    try {
      final Map<String, Object?> j = jsonDecode(raw) as Map<String, Object?>;
      final PairingInfo info = PairingInfo(
        host: j['h'] as String,
        port: (j['p'] as num).toInt(),
        token: j['t'] as String,
        name: (j['n'] as String?) ?? '',
      );
      if (!state.busy && state.lastServer == null) {
        state = ClientState(lastServer: info, result: state.result);
      }
    } on Object {
      // Ajuste corrupto: se ignora.
    }
  }

  Future<void> sync(PairingInfo info) async {
    if (state.busy) {
      return;
    }
    state = ClientState(busy: true, lastServer: info, progress: const SyncProgress('Preparando'));
    try {
      final SyncResult r = await ref.read(syncClientProvider).synchronize(
            info,
            onProgress: (SyncProgress p) => state = ClientState(busy: true, lastServer: info, progress: p),
          );
      await ref.read(settingsProvider).set(
            SettingsStore.lastServerKey,
            jsonEncode(<String, Object?>{'h': info.host, 'p': info.port, 't': info.token, 'n': r.peerName}),
          );
      final PairingInfo paired = PairingInfo(host: info.host, port: info.port, token: info.token, name: r.peerName);
      state = ClientState(lastServer: paired, result: r);
      // Emparejado: a partir de aquí todo cambio viaja solo, en tiempo real.
      await ref.read(liveSyncProvider.notifier).start(paired);
    } on Failure catch (e) {
      state = ClientState(lastServer: info, error: e.message);
    } on Object catch (e) {
      state = ClientState(lastServer: info, error: '$e');
    }
  }
}

final NotifierProvider<SyncClientController, ClientState> syncClientControllerProvider =
    NotifierProvider<SyncClientController, ClientState>(SyncClientController.new);

/// Sincronización en vivo del celular con el PC emparejado.
final class LiveSyncController extends Notifier<LiveSyncSnapshot> {
  StreamSubscription<LiveSyncSnapshot>? _snapSub;
  StreamSubscription<AppLifecycleState>? _lifeSub;

  LiveSyncEngine get _engine => ref.read(liveSyncEngineProvider);

  @override
  LiveSyncSnapshot build() {
    final LiveSyncEngine engine = ref.watch(liveSyncEngineProvider);
    _snapSub = engine.snapshots.listen((LiveSyncSnapshot s) => state = s);
    _lifeSub = LifecycleCoordinator.instance.states.listen(_onLifecycle);
    ref.onDispose(() {
      unawaited(_snapSub?.cancel());
      unawaited(_lifeSub?.cancel());
    });
    return engine.current;
  }

  /// Al abrir la app en el celular: reanuda con el último PC emparejado.
  Future<void> startIfPaired() async {
    if (!Platform.isAndroid || _engine.isRunning) {
      return;
    }
    final SettingsStore settings = ref.read(settingsProvider);
    if (await settings.get(SettingsStore.liveSyncKey) == '0') {
      return;
    }
    final String? raw = await settings.get(SettingsStore.lastServerKey);
    if (raw == null) {
      return;
    }
    try {
      final Map<String, Object?> j = jsonDecode(raw) as Map<String, Object?>;
      await _engine.start(PairingInfo(
        host: j['h'] as String,
        port: (j['p'] as num).toInt(),
        token: j['t'] as String,
        name: (j['n'] as String?) ?? '',
      ));
    } on Object {
      // Emparejamiento corrupto: se requiere un nuevo escaneo.
    }
  }

  Future<void> start(PairingInfo info) async {
    await ref.read(settingsProvider).set(SettingsStore.liveSyncKey, '1');
    await _engine.start(info);
  }

  Future<void> setEnabled({required bool enabled}) async {
    await ref.read(settingsProvider).set(SettingsStore.liveSyncKey, enabled ? '1' : '0');
    if (enabled) {
      await startIfPaired();
    } else {
      await _engine.stop();
    }
  }

  /// Desvincula el PC: detiene el modo en vivo y borra el emparejamiento.
  Future<void> forget() async {
    await _engine.stop();
    await ref.read(settingsProvider).set(SettingsStore.lastServerKey, null);
    await ref.read(settingsProvider).set(SettingsStore.livePushCursorKey, null);
  }

  Future<void> _onLifecycle(AppLifecycleState s) async {
    if (!_engine.isRunning) {
      return;
    }
    switch (s) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        // Deja que el tracker vuelque la posición y la envía antes de dormir.
        await LifecycleCoordinator.instance.flushAll();
        await _engine.pushNow();
        if (s == AppLifecycleState.paused) {
          _engine.pause();
        }
      case AppLifecycleState.resumed:
        _engine.resume();
      case AppLifecycleState.detached:
        await _engine.pushNow();
    }
  }
}

final NotifierProvider<LiveSyncController, LiveSyncSnapshot> liveSyncProvider =
    NotifierProvider<LiveSyncController, LiveSyncSnapshot>(LiveSyncController.new);
