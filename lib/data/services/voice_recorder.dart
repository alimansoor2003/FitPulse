import 'dart:typed_data';

import 'package:record/record.dart';

import '../../domain/voice_clip.dart';

/// The microphone, behind an interface so tests can speak for it.
abstract class VoiceRecorder {
  /// Asks for microphone access if it has not been decided yet.
  Future<bool> requestPermission();

  /// Starts listening. The stream carries PCM in the [kVoiceSampleRate]
  /// format and closes after [stop] once the last chunk is delivered.
  Future<Stream<Uint8List>> start();

  Future<void> stop();

  /// Also ends a recording that is still running.
  Future<void> dispose();
}

class MicVoiceRecorder implements VoiceRecorder {
  final AudioRecorder _recorder = AudioRecorder();

  @override
  Future<bool> requestPermission() => _recorder.hasPermission();

  @override
  Future<Stream<Uint8List>> start() => _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: kVoiceSampleRate,
          numChannels: 1,
        ),
      );

  @override
  Future<void> stop() async {
    await _recorder.stop();
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}
