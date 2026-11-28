import 'dart:io';
import 'dart:math';

import 'package:network_info_plus/network_info_plus.dart';

import '../../../core/constants/network_constants.dart';

/// Datos de emparejamiento codificados en el QR.
final class PairingInfo {
  const PairingInfo({required this.host, required this.port, required this.token, this.name = ''});

  final String host;
  final int port;
  final String token;
  final String name;

  Uri get baseUri => Uri(scheme: 'http', host: host, port: port);

  /// `aether://pair?h=192.168.1.20&p=8765&t=K7Q2M9XA&n=PC-Estudio`
  String toPayload() => Uri(
        scheme: NetworkConstants.pairingScheme,
        host: 'pair',
        queryParameters: <String, String>{'h': host, 'p': '$port', 't': token, 'n': name},
      ).toString();

  static PairingInfo? tryParse(String raw) {
    final Uri? uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != NetworkConstants.pairingScheme) {
      return null;
    }
    final String? h = uri.queryParameters['h'];
    final int? port = int.tryParse(uri.queryParameters['p'] ?? '');
    final String? t = uri.queryParameters['t'];
    if (h == null || port == null || t == null || !QrPairingService.isValidHost(h)) {
      return null;
    }
    return PairingInfo(host: h, port: port, token: t, name: uri.queryParameters['n'] ?? '');
  }
}

/// Descubrimiento de IP local y generación de credenciales efímeras.
final class QrPairingService {
  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Código de 8 caracteres sin ambigüedades (0/O, 1/I).
  static String generateToken() {
    final Random rnd = Random.secure();
    return List<String>.generate(8, (_) => _alphabet[rnd.nextInt(_alphabet.length)]).join();
  }

  static String formatToken(String token) =>
      token.length == 8 ? '${token.substring(0, 4)}-${token.substring(4)}' : token;

  static String normalizeToken(String input) => input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// Sólo IPv4 privadas (RFC 1918) o loopback: el protocolo es estrictamente LAN.
  static bool isValidHost(String host) {
    final InternetAddress? a = InternetAddress.tryParse(host);
    if (a == null || a.type != InternetAddressType.IPv4) {
      return false;
    }
    final List<int> o = a.rawAddress;
    return o[0] == 10 ||
        o[0] == 127 ||
        (o[0] == 192 && o[1] == 168) ||
        (o[0] == 172 && o[1] >= 16 && o[1] <= 31) ||
        (o[0] == 169 && o[1] == 254);
  }

  /// IP local preferente: Wi-Fi → 192.168.x → 10.x → 172.16-31.x.
  Future<String?> localIp() async {
    try {
      final String? wifi = await NetworkInfo().getWifiIP();
      if (wifi != null && isValidHost(wifi) && !wifi.startsWith('127.')) {
        return wifi;
      }
    } on Object {
      // Sin permisos o sin Wi-Fi: se usa la enumeración de interfaces.
    }
    final List<NetworkInterface> ifaces =
        await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    final List<String> candidates = <String>[
      for (final NetworkInterface i in ifaces)
        if (!RegExp(r'(vEthernet|VirtualBox|VMware|WSL|Hyper-V|Loopback|docker)', caseSensitive: false)
            .hasMatch(i.name))
          for (final InternetAddress a in i.addresses)
            if (isValidHost(a.address) && !a.address.startsWith('127.') && !a.address.startsWith('169.254.'))
              a.address,
    ];
    int rank(String ip) => ip.startsWith('192.168.') ? 0 : (ip.startsWith('10.') ? 1 : 2);
    candidates.sort((String a, String b) => rank(a).compareTo(rank(b)));
    return candidates.firstOrNull;
  }
}
