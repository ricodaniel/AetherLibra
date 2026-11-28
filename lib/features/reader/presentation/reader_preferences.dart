import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/settings_store.dart';
import '../../../core/di/providers.dart';
import '../../../core/theme/aether_theme.dart';

/// Perfil cromático persistente del visor.
final class ReaderPaletteNotifier extends Notifier<ReaderPalette> {
  @override
  ReaderPalette build() {
    unawaited(_load());
    return ReaderPalette.carbon;
  }

  Future<void> _load() async {
    final String? id = await ref.read(settingsProvider).get(SettingsStore.readerPaletteKey);
    if (id != null) {
      state = ReaderPalette.fromId(id);
    }
  }

  void set(ReaderPalette p) {
    state = p;
    unawaited(ref.read(settingsProvider).set(SettingsStore.readerPaletteKey, p.id));
  }

  void cycle() => set(ReaderPalette.values[(state.index + 1) % ReaderPalette.values.length]);
}

final NotifierProvider<ReaderPaletteNotifier, ReaderPalette> readerPaletteProvider =
    NotifierProvider<ReaderPaletteNotifier, ReaderPalette>(ReaderPaletteNotifier.new);

/// Color de subrayado activo (índice de la paleta).
final class HighlightColorNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int i) => state = i;
}

final NotifierProvider<HighlightColorNotifier, int> highlightColorProvider =
    NotifierProvider<HighlightColorNotifier, int>(HighlightColorNotifier.new);
