import 'dart:async';
import 'dart:typed_data';

import 'package:fitpulse/data/services/voice_recorder.dart';

/// A microphone the test speaks into.
class FakeVoiceRecorder implements VoiceRecorder {
  FakeVoiceRecorder({this.allowed = true, this.failsToStart = false});

  final bool allowed;
  final bool failsToStart;
  final StreamController<Uint8List> _audio = StreamController<Uint8List>();

  bool started = false;
  bool disposed = false;

  /// Delivered only once [stop] is called, like the tail of a real recording.
  Uint8List? lastWords;

  static Uint8List sound(Duration length, {int amplitude = 6000}) {
    final int samples = length.inMilliseconds * 16;
    final ByteData data = ByteData(samples * 2);
    for (int i = 0; i < samples; i++) {
      data.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  void hear(Duration length, {int amplitude = 6000}) =>
      _audio.add(sound(length, amplitude: amplitude));

  @override
  Future<bool> requestPermission() async => allowed;

  @override
  Future<Stream<Uint8List>> start() async {
    if (failsToStart) throw StateError('microphone busy');
    started = true;
    return _audio.stream;
  }

  @override
  Future<void> stop() async {
    if (lastWords != null) _audio.add(lastWords!);
    unawaited(_audio.close());
  }

  @override
  Future<void> dispose() async => disposed = true;
}
