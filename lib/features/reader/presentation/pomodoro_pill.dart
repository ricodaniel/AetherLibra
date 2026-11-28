import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/glass_surface.dart';

enum PomodoroPhase { idle, focus, rest }

final class PomodoroState {
  const PomodoroState({
    this.phase = PomodoroPhase.idle,
    this.remaining = PomodoroController.focusDuration,
    this.running = false,
    this.completedCycles = 0,
  });

  final PomodoroPhase phase;
  final Duration remaining;
  final bool running;
  final int completedCycles;

  Duration get total => phase == PomodoroPhase.rest ? PomodoroController.restDuration : PomodoroController.focusDuration;
  double get fraction => 1 - remaining.inSeconds / total.inSeconds;

  PomodoroState copyWith({PomodoroPhase? phase, Duration? remaining, bool? running, int? completedCycles}) => PomodoroState(
        phase: phase ?? this.phase,
        remaining: remaining ?? this.remaining,
        running: running ?? this.running,
        completedCycles: completedCycles ?? this.completedCycles,
      );
}

/// Temporizador de enfoque 25/5 global (persiste entre libros).
final class PomodoroController extends Notifier<PomodoroState> {
  static const Duration focusDuration = Duration(minutes: 25);
  static const Duration restDuration = Duration(minutes: 5);

  Timer? _timer;

  @override
  PomodoroState build() {
    ref.onDispose(() => _timer?.cancel());
    return const PomodoroState();
  }

  void toggle() {
    if (state.phase == PomodoroPhase.idle) {
      state = const PomodoroState(phase: PomodoroPhase.focus, running: true);
      _start();
    } else if (state.running) {
      _timer?.cancel();
      state = state.copyWith(running: false);
    } else {
      state = state.copyWith(running: true);
      _start();
    }
  }

  void reset() {
    _timer?.cancel();
    state = const PomodoroState();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final Duration next = state.remaining - const Duration(seconds: 1);
    if (next > Duration.zero) {
      state = state.copyWith(remaining: next);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    unawaited(SystemSound.play(SystemSoundType.alert));
    if (state.phase == PomodoroPhase.focus) {
      state = state.copyWith(phase: PomodoroPhase.rest, remaining: restDuration, completedCycles: state.completedCycles + 1);
    } else {
      state = state.copyWith(phase: PomodoroPhase.focus, remaining: focusDuration);
    }
  }
}

final NotifierProvider<PomodoroController, PomodoroState> pomodoroProvider =
    NotifierProvider<PomodoroController, PomodoroState>(PomodoroController.new);

/// Píldora flotante del Pomodoro, visible incluso con el HUD oculto.
class PomodoroPill extends ConsumerWidget {
  const PomodoroPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PomodoroState s = ref.watch(pomodoroProvider);
    if (s.phase == PomodoroPhase.idle) {
      return const SizedBox.shrink();
    }
    final bool rest = s.phase == PomodoroPhase.rest;
    final Color c = rest ? AetherColors.emerald : AetherColors.amber;
    return GestureDetector(
      onTap: ref.read(pomodoroProvider.notifier).toggle,
      onLongPress: ref.read(pomodoroProvider.notifier).reset,
      child: Tooltip(
        message: 'Toque: pausar/reanudar · Mantener: reiniciar',
        child: GlassSurface(
          radius: 999,
          blur: 12,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          borderColor: c.withValues(alpha: 0.6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(value: s.fraction, strokeWidth: 2.4, color: c, backgroundColor: AetherColors.stroke),
              ),
              const SizedBox(width: 8),
              Text(
                '${rest ? 'Descanso' : 'Enfoque'} ${Formatters.clock(s.remaining)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: s.running ? AetherColors.textPrimary : AetherColors.textSecondary,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              if (!s.running) ...<Widget>[
                const SizedBox(width: 6),
                const Icon(Icons.pause_rounded, size: 16, color: AetherColors.textSecondary),
              ],
              if (s.completedCycles > 0) ...<Widget>[
                const SizedBox(width: 8),
                Text('×${s.completedCycles}', style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
