import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';

import 'alarms.dart';
import 'platform/files_stub.dart' if (dart.library.io) 'platform/files_io.dart';

/// Records one voice note. The sound is kept in memory only and is never written to the phone (SRS 4.4).
abstract class VoiceRecorder {
  /// False = the microphone is not allowed.
  Future<bool> start();

  /// The recording as a WAV file.
  Future<Uint8List> stop();
  Future<void> dispose();
}

class MicRecorder implements VoiceRecorder {
  static const rate = 16000; // what Whisper uses; 60 s is about 2 MB
  final _mic = AudioRecorder();
  final _pcm = BytesBuilder(copy: false);
  final _done = Completer<void>();

  @override
  Future<bool> start() async {
    if (!await _mic.hasPermission()) return false;
    final sound = await _mic.startStream(
        const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: rate, numChannels: 1));
    sound.listen(_pcm.add, onDone: () {
      if (!_done.isCompleted) _done.complete();
    });
    return true;
  }

  @override
  Future<Uint8List> stop() async {
    await _mic.stop();
    await _done.future.timeout(const Duration(seconds: 1), onTimeout: () {}); // the last piece of sound
    return wavFile(_pcm.takeBytes(), rate);
  }

  @override
  Future<void> dispose() => _mic.dispose();
}

/// Adds the 44-byte WAV header to 16-bit mono sound.
Uint8List wavFile(Uint8List pcm, int rate) {
  final h = ByteData(44);
  void text(int at, String s) {
    for (var i = 0; i < 4; i++) {
      h.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little); // PCM
  h.setUint16(22, 1, Endian.little); // mono
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  text(36, 'data');
  h.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder()..add(h.buffer.asUint8List())..add(pcm)).takeBytes();
}

/// Null = the patient did not choose a photo.
Future<Uint8List?> pickMeterPhoto({required bool camera}) async {
  final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 88);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  await deleteCopy(file.path);
  return bytes;
}

/// The microphone, camera and alarms. Tests replace them.
class Devices {
  const Devices({this.recorder = MicRecorder.new, this.photo = pickMeterPhoto, this.alarms});
  final VoiceRecorder Function() recorder;
  final Future<Uint8List?> Function({required bool camera}) photo;
  final PhoneAlarms? alarms; // null in the browser
}
