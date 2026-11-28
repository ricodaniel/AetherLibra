import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/network_constants.dart';
import '../../../core/database/settings_store.dart';
import '../../../core/di/providers.dart';
import '../../../core/errors/failures.dart';
import '../data/aether_http_server.dart';
import '../data/aether_sync_client.dart';
import '../data/qr_pairing_service.dart';

final class ServerState {
  const ServerState({
    this.running = false,
    this.starting = false,
    this.ip,
    this.token,
    this.events = const <SyncServerEvent>[],
    this.error,
  });

  final bool running;
  final bool starting;
  final String? ip;
  final String? token;
  final List<SyncServerEvent> events;
  final String? error;

  PairingInfo? pairing(String name) => (ip == null || token == null)
      ? null
      : PairingInfo(host: ip!, port: NetworkConstants.syncPort, token: token!, name: name);

  ServerState copyWith({bool? running, bool? starting, String? ip, String? token, List<SyncServerEvent>? events, String? error}) =>
      ServerState(
        running: running ?? this.running,
        starting: starting ?? this.starting,
        ip: ip ?? this.ip,
        token: token ?? this.token,
        events: events ?? this.events,
        error: error,
      );
}

/// Ciclo de vida del nodo servidor AetherSync.
final class SyncServerController extends Notifier<ServerState> {
  AetherHttpServer? _server;
  StreamSubscription<SyncServerEvent>? _sub;

  @override
  ServerState build() {
    ref.onDispose(() {
      unawaited(_sub?.cancel());
      unawaited(_server?.dispose());
    });
    return const ServerState();
  }

  Future<void> start() async {
    if (state.running || state.starting) {
      return;
    }
    state = state.copyWith(starting: true);
    try {
      final String? ip = await ref.read(pairingServiceProvider).localIp();
      final String token = QrPairingService.generateToken();
      final AetherHttpServer server = AetherHttpServer(service: ref.read(syncServiceProvider), token: token);
      _sub = server.events.listen((SyncServerEvent e) {
        final List<SyncServerEvent> next = <SyncServerEvent>[e, ...state.events];
        state = state.copyWith(events: next.length > 60 ? next.sublist(0, 60) : next);
      });
      await server.start();
      _server = server;
      state = ServerState(running: true, ip: ip ?? '127.0.0.1', token: token, events: state.events);
    } on Object catch (e) {
      state = ServerState(error: 'No se pudo iniciar el servidor: $e', events: state.events);
    }
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    await _server?.dispose();
    _server = null;
    state = ServerState(events: state.events);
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
      state = ClientState(
        lastServer: PairingInfo(host: info.host, port: info.port, token: info.token, name: r.peerName),
        result: r,
      );
    } on Failure catch (e) {
      state = ClientState(lastServer: info, error: e.message);
    } on Object catch (e) {
      state = ClientState(lastServer: info, error: '$e');
    }
  }
}

final NotifierProvider<SyncClientController, ClientState> syncClientControllerProvider =
    NotifierProvider<SyncClientController, ClientState>(SyncClientController.new);
