import 'dart:io';

import '../../../core/constants/network_constants.dart';

/// Regla de entrada del Firewall de Windows para AetherSync.
///
/// La regla es **por puerto** (no por ejecutable), así sigue valiendo aunque
/// AetherLibra se mueva de carpeta o se actualice, y se limita a la subred
/// local en todos los perfiles: Windows marca muchas redes Wi-Fi/Ethernet
/// domésticas como "Pública" y ahí la regla de "redes privadas" no sirve.
abstract final class WindowsFirewall {
  static const String ruleName = 'AetherLibra-AetherSync';

  static String get _portRange =>
      '${NetworkConstants.syncPort}-${NetworkConstants.syncPort + NetworkConstants.syncPortCount - 1}';

  /// ¿Existe ya la regla? (`netsh ... show rule` no requiere administrador).
  static Future<bool> hasRule() async {
    if (!Platform.isWindows) {
      return true;
    }
    try {
      final ProcessResult r = await Process.run(
        'netsh',
        <String>['advfirewall', 'firewall', 'show', 'rule', 'name=$ruleName'],
      );
      return r.exitCode == 0;
    } on Object {
      return true; // Sin poder comprobarlo no se insiste al usuario.
    }
  }

  /// Crea la regla pidiendo permiso de administrador (UAC). Devuelve `true`
  /// si quedó creada; `false` si el usuario canceló o falló.
  static Future<bool> allow() async {
    if (!Platform.isWindows) {
      return true;
    }
    final String netshArgs = 'advfirewall firewall add rule name=$ruleName dir=in action=allow '
        'protocol=TCP localport=$_portRange remoteip=localsubnet profile=any';
    final String script = r"$ErrorActionPreference='Stop'; "
        "\$p = Start-Process -FilePath netsh -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList '$netshArgs'; "
        r'exit $p.ExitCode';
    try {
      final ProcessResult r = await Process.run(
        'powershell',
        <String>['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script],
      );
      return r.exitCode == 0 && await hasRule();
    } on Object {
      return false;
    }
  }
}
