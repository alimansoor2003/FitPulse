import 'dart:math' as math;
import 'dart:typed_data';

/// The one format the app records in: 16 kHz mono 16-bit PCM. It is what
/// speech models work at, and keeps a ten-second meal around 300 KB.
const int kVoiceSampleRate = 16000;
const int kVoiceBytesPerSecond = kVoiceSampleRate * 2;

/// The longest recording the food logger accepts before finishing by itself.
const Duration kMaxVoiceLength = Duration(seconds: 60);

/// How much audio [byteCount] bytes of PCM hold.
Duration voiceLength(int byteCount) =>
    Duration(milliseconds: byteCount * 1000 ~/ kVoiceBytesPerSecond);

/// The loudest sample in [pcm], from 0 (digital silence) to 1.
double voicePeak(Uint8List pcm) {
  final ByteData data = ByteData.sublistView(pcm);
  int peak = 0;
  for (int i = 0; i + 1 < pcm.length; i += 2) {
    peak = math.max(peak, data.getInt16(i, Endian.little).abs());
  }
  return peak / 32768;
}

/// A finished recording. It only ever lives in memory: nothing writes it to
/// storage, so it is gone once the food sheet closes.
class VoiceClip {
  VoiceClip(this.pcm);

  final Uint8List pcm;

  static const String mimeType = 'audio/wav';

  late final Duration length = voiceLength(pcm.length);

  /// An accidental double tap rather than a sentence.
  bool get isTooShort => length < const Duration(milliseconds: 600);

  /// Nothing above the noise floor. Android also delivers pure zeros when the
  /// system-wide microphone switch is off.
  late final bool isSilent = voicePeak(pcm) < 0.01;

  /// [pcm] behind the 44-byte header that makes it a playable WAV file.
  Uint8List toWav() {
    final Uint8List wav = Uint8List(44 + pcm.length);
    final ByteData header = ByteData.sublistView(wav, 0, 44);
    void tag(int offset, String text) =>
        wav.setRange(offset, offset + 4, text.codeUnits);
    tag(0, 'RIFF');
    header.setUint32(4, 36 + pcm.length, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, 1, Endian.little); // mono
    header.setUint32(24, kVoiceSampleRate, Endian.little);
    header.setUint32(28, kVoiceBytesPerSecond, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    header.setUint32(40, pcm.length, Endian.little);
    wav.setRange(44, wav.length, pcm);
    return wav;
  }
}
