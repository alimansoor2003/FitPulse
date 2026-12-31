import 'dart:typed_data';

import 'package:fitpulse/domain/voice_clip.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _tone(int samples, int amplitude) {
  final ByteData data = ByteData(samples * 2);
  for (int i = 0; i < samples; i++) {
    data.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('wraps the samples in a valid 16 kHz mono WAV header', () {
    final Uint8List pcm = _tone(16000, 5000);
    final Uint8List wav = VoiceClip(pcm).toWav();
    final ByteData header = ByteData.sublistView(wav);

    expect(String.fromCharCodes(wav, 0, 4), 'RIFF');
    expect(header.getUint32(4, Endian.little), wav.length - 8);
    expect(String.fromCharCodes(wav, 8, 16), 'WAVEfmt ');
    expect(header.getUint16(22, Endian.little), 1);
    expect(header.getUint32(24, Endian.little), 16000);
    expect(header.getUint32(28, Endian.little), 32000);
    expect(String.fromCharCodes(wav, 36, 40), 'data');
    expect(header.getUint32(40, Endian.little), pcm.length);
    expect(wav.sublist(44), pcm);
  });

  test('knows its length, and an accidental tap from a sentence', () {
    expect(VoiceClip(_tone(16000, 5000)).length, const Duration(seconds: 1));
    expect(VoiceClip(_tone(16000, 5000)).isTooShort, isFalse);
    expect(VoiceClip(_tone(3200, 5000)).isTooShort, isTrue);
    expect(VoiceClip(Uint8List(0)).isTooShort, isTrue);
  });

  test('tells silence from speech, and survives the loudest sample', () {
    expect(VoiceClip(_tone(16000, 0)).isSilent, isTrue);
    expect(VoiceClip(_tone(16000, 100)).isSilent, isTrue);
    expect(VoiceClip(_tone(16000, 1500)).isSilent, isFalse);
    expect(voicePeak(_tone(10, 32767)), closeTo(1, 0.001));
    expect(voicePeak(Uint8List.fromList(<int>[0, 0x80, 7])), 1);
  });
}
