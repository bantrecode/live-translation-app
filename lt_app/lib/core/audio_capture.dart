import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'config.dart';

typedef BlockCallback = void Function(String source, Int16List block);

Int16List _pcm16(Uint8List bytes) {
  final copy = Uint8List.fromList(bytes); // guarantees 2-byte alignment
  return copy.buffer.asInt16List(0, copy.lengthInBytes ~/ 2);
}

/// Captures the microphone ('mic') and the system output mix ('sys') as separate 16 kHz mono PCM16
/// streams. Windows: `record` for the mic, native WASAPI loopback (windows/runner/win_audio.cpp) for system audio.
class AudioCapture {
  static const _win = MethodChannel('lt/winaudio');
  final _recorder = AudioRecorder();
  Timer? _sysPoll;
  final _subs = <StreamSubscription>[];
  bool _sysRunning = false;

  /// Returns a list of human-readable problems for sources that could not be opened.
  Future<List<String>> start(Set<String> wanted, BlockCallback onBlock) async {
    final problems = <String>[];
    if (wanted.contains('sys')) {
      try {
        await _win.invokeMethod('start');
        _sysRunning = true;
        // the native side buffers; polling keeps threading simple and safe
        _sysPoll = Timer.periodic(const Duration(milliseconds: 100), (_) async {
          final data = await _win.invokeMethod<Uint8List>('read');
          if (data != null && data.length >= 2) onBlock('sys', _pcm16(data));
        });
      } catch (e) {
        problems.add('Không thu được âm thanh hệ thống: $e');
      }
    }
    if (wanted.contains('mic')) {
      try {
        if (!await _recorder.hasPermission()) throw 'chưa được cấp quyền micro';
        final stream = await _recorder.startStream(const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
        ));
        _subs.add(stream.listen((b) => onBlock('mic', _pcm16(b))));
      } catch (e) {
        problems.add('Không mở được micro: $e');
      }
    }
    return problems;
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    if (await _recorder.isRecording()) await _recorder.stop();
    _sysPoll?.cancel();
    if (_sysRunning) {
      await _win.invokeMethod('stop');
      _sysRunning = false;
    }
  }
}
