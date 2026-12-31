import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/neon_button.dart';
import '../../../data/services/voice_recorder.dart';
import '../../../domain/voice_clip.dart';
import '../../../state/nutrition_providers.dart';

/// Listens from the moment it appears until Done, Cancel or the time limit.
///
/// It owns the microphone: removing this widget in any way - including the
/// sheet being swiped shut - releases it.
class VoiceRecordingView extends ConsumerStatefulWidget {
  const VoiceRecordingView({
    super.key,
    required this.onDone,
    required this.onCancel,
  });

  final ValueChanged<VoiceClip> onDone;

  /// Called with a line to show the user when the recording ended for a
  /// reason other than them pressing Cancel.
  final ValueChanged<String?> onCancel;

  @override
  ConsumerState<VoiceRecordingView> createState() => _VoiceRecordingViewState();
}

class _VoiceRecordingViewState extends ConsumerState<VoiceRecordingView>
    with WidgetsBindingObserver {
  static const int _barCount = 32;

  late final VoiceRecorder _recorder = ref.read(voiceRecorderFactoryProvider)();
  final BytesBuilder _pcm = BytesBuilder();
  final Completer<void> _streamClosed = Completer<void>();
  StreamSubscription<Uint8List>? _chunks;

  /// Repaints the timer and bars without rebuilding the rest of the sheet.
  final ValueNotifier<List<double>> _levels =
      ValueNotifier<List<double>>(List<double>.filled(_barCount, 0));

  bool _listening = false;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_chunks?.cancel());
    unawaited(_recorder.dispose().catchError((Object _) {}));
    _levels.dispose();
    super.dispose();
  }

  /// Android silences the microphone for apps in the background, so what
  /// followed would be a recording with a hole in it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_listening && state == AppLifecycleState.paused) {
      _cancel('Recording stopped because you left the app.');
    }
  }

  Future<void> _start() async {
    try {
      if (!await _recorder.requestPermission()) {
        _cancel(
          'FitPulse needs the microphone for this. Allow it in your phone\'s '
          'Settings > Apps > FitPulse > Permissions, or type the meal.',
        );
        return;
      }
      if (!mounted || _ended) return;
      // Fired before the microphone opens to keep the buzz out of the
      // recording, but never waited for: it must not hold up listening.
      unawaited(HapticFeedback.mediumImpact());
      final Stream<Uint8List> stream = await _recorder.start();
      if (!mounted || _ended) return;
      _chunks = stream.listen(
        _onChunk,
        onError: (Object _) => _micFailed(),
        onDone: () {
          if (!_streamClosed.isCompleted) _streamClosed.complete();
        },
      );
      setState(() => _listening = true);
    } catch (_) {
      _micFailed();
    }
  }

  void _micFailed() => _cancel(
        'The microphone could not start. Another app may be using it.',
      );

  void _onChunk(Uint8List chunk) {
    _pcm.add(chunk);
    if (_ended || !mounted) return;
    // Square root, or normal speech barely moves the bars.
    _levels.value = <double>[
      ..._levels.value.skip(1),
      math.sqrt(voicePeak(chunk)),
    ];
    if (voiceLength(_pcm.length) >= kMaxVoiceLength) unawaited(_finish());
  }

  void _cancel(String? reason) {
    if (_ended || !mounted) return;
    _ended = true;
    widget.onCancel(reason);
  }

  Future<void> _finish() async {
    if (_ended || !_listening) return;
    _ended = true;
    try {
      await _recorder.stop();
      // The last words are still on their way when stop returns.
      await _streamClosed.future.timeout(const Duration(seconds: 1));
    } catch (_) {
      // What already arrived is still worth using.
    }
    if (!mounted) return;
    HapticFeedback.selectionClick();

    final VoiceClip clip = VoiceClip(_pcm.takeBytes());
    if (clip.isTooShort) {
      widget.onCancel('That was too short. Tap the mic and say what you ate.');
    } else if (clip.isSilent) {
      widget.onCancel(
        'No sound came through. Check that the microphone is not switched '
        'off, then try again.',
      );
    } else {
      widget.onDone(clip);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const SizedBox(height: 6),
        Text(
          _listening ? 'Listening' : 'Starting the microphone...',
          style: AppText.title,
        ),
        const SizedBox(height: 5),
        Text(
          'Say each food and how much you had.',
          textAlign: TextAlign.center,
          style: AppText.caption,
        ),
        const SizedBox(height: 20),
        ExcludeSemantics(
          child: SizedBox(
            height: 64,
            width: double.infinity,
            child: CustomPaint(painter: _LevelPainter(_levels)),
          ),
        ),
        const SizedBox(height: 14),
        // Counts audio received rather than time passed, so it stops if the
        // microphone does.
        ValueListenableBuilder<List<double>>(
          valueListenable: _levels,
          builder: (BuildContext context, _, __) => Text(
            '${_clock(voiceLength(_pcm.length))} / ${_clock(kMaxVoiceLength)}',
            style: sora(15, 600),
          ),
        ),
        const SizedBox(height: 20),
        NeonButton(
          label: 'DONE',
          height: 52,
          icon: Icons.check_rounded,
          enabled: _listening,
          onPressed: _finish,
        ),
        const SizedBox(height: 10),
        GhostButton(
          label: 'Cancel',
          icon: Icons.close_rounded,
          onPressed: () => _cancel(null),
        ),
      ],
    );
  }

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _LevelPainter extends CustomPainter {
  _LevelPainter(this.levels) : super(repaint: levels);

  final ValueNotifier<List<double>> levels;

  @override
  void paint(Canvas canvas, Size size) {
    final List<double> values = levels.value;
    final double slot = size.width / values.length;
    final double width = slot * 0.5;
    final Paint paint = Paint()
      ..shader = AppColors.accentGradient.createShader(Offset.zero & size);
    for (int i = 0; i < values.length; i++) {
      final double height =
          math.max(width, values[i].clamp(0.0, 1.0) * size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(slot * (i + 0.5), size.height / 2),
            width: width,
            height: height,
          ),
          Radius.circular(width / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LevelPainter old) => old.levels != levels;
}
