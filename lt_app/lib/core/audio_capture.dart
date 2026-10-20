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

  /// Playback devices (speakers, headphones...) that can be captured: `{id, name}`.
  static Future<List<({String id, String name})>> speakers() async {
    final list = await _win.invokeMethod<List<Object?>>('devices') ?? const [];
    return [
      for (final m in list.cast<Map<Object?, Object?>>()) (id: m['id'] as String, name: m['name'] as String),
    ];
  }

  /// Microphones, as `{id, name}`.
  static Future<List<({String id, String name})>> microphones() async {
    final rec = AudioRecorder();
    try {
      return [for (final d in await rec.listInputDevices()) (id: d.id, name: d.label)];
    } finally {
      await rec.dispose();
    }
  }

  /// Returns a list of human-readable problems for sources that could not be opened.
  /// An empty [micId] / [speakerId] means the Windows default device.
  Future<List<String>> start(Set<String> wanted, BlockCallback onBlock, {String micId = '', String speakerId = ''}) async {
    final problems = <String>[];
    if (wanted.contains('sys')) {
      try {
        await _win.invokeMethod('start', speakerId.isEmpty ? null : speakerId);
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
        InputDevice? device;
        if (micId.isNotEmpty) {
          for (final d in await _recorder.listInputDevices()) {
            if (d.id == micId) device = d;
          }
          if (device == null) problems.add('Không thấy micro đã chọn, dùng micro mặc định');
        }
        final stream = await _recorder.startStream(RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
          device: device,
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
