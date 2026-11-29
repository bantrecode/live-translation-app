import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../config/config.dart';

typedef BlockCallback = void Function(String source, Int16List block);

Int16List _pcm16(Uint8List bytes) {
  final copy = Uint8List.fromList(bytes); // guarantees 2-byte alignment
  return copy.buffer.asInt16List(0, copy.lengthInBytes ~/ 2);
}

/// Captures the microphone ('mic') and the system output mix ('sys') as separate 16 kHz mono PCM16
/// streams.
/// - Windows: `record` for mic, native WASAPI loopback (win_audio.cpp) for system audio.
/// - Android: `record` for mic, `lt/android_audio` (AudioPlaybackCapture on Android 10+) for system playback audio.
class AudioCapture {
  static const _win = MethodChannel('lt/winaudio');
  static const _android = MethodChannel('lt/android_audio');
  final _recorder = AudioRecorder();
  Timer? _sysPoll;
  final _subs = <StreamSubscription>[];
  bool _sysRunning = false;

  /// Playback devices (speakers, headphones...) that can be captured: `{id, name}`.
  static Future<List<({String id, String name})>> speakers() async {
    if (Platform.isWindows) {
      try {
        final list = await _win.invokeMethod<List<Object?>>('devices') ?? const [];
        return [
          for (final m in list.cast<Map<Object?, Object?>>()) (id: m['id'] as String, name: m['name'] as String),
        ];
      } catch (_) {
        return const [];
      }
    }
    return const [];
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

  /// Listens to the microphone [deviceId] ('' = default) for [duration] and returns the loudest 100 ms
  /// block (int16 RMS). Used by the "check microphone" tool; do not call while recording.
  static Future<double> measureMic(String deviceId, Duration duration) async {
    final rec = AudioRecorder();
    try {
      InputDevice? device;
      if (deviceId.isNotEmpty) {
        for (final d in await rec.listInputDevices()) {
          if (d.id == deviceId) device = d;
        }
      }
      final stream = await rec.startStream(RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
        device: device,
      ));
      var loudest = 0.0;
      final pending = <int>[]; // bytes carried over so every window is exactly 100 ms
      final sub = stream.listen((bytes) {
        pending.addAll(bytes);
        const window = sampleRate ~/ 10 * 2;
        while (pending.length >= window) {
          final block = _pcm16(Uint8List.fromList(pending.sublist(0, window)));
          pending.removeRange(0, window);
          var sum = 0.0;
          for (final v in block) {
            sum += v * v;
          }
          final rms = math.sqrt(sum / block.length);
          if (rms > loudest) loudest = rms;
        }
      });
      await Future<void>.delayed(duration);
      await sub.cancel();
      await rec.stop();
      return loudest;
    } finally {
      await rec.dispose();
    }
  }

  /// Returns a list of human-readable problems for sources that could not be opened.
  /// An empty [micId] / [speakerId] means the default device.
  Future<List<String>> start(Set<String> wanted, BlockCallback onBlock, {String micId = '', String speakerId = ''}) async {
    final problems = <String>[];
    if (wanted.contains('sys')) {
      if (Platform.isWindows) {
        try {
          await _win.invokeMethod('start', speakerId.isEmpty ? null : speakerId);
          _sysRunning = true;
          // the native side buffers; polling keeps threading simple and safe
          _sysPoll = Timer.periodic(const Duration(milliseconds: 50), (_) async {
            final data = await _win.invokeMethod<Uint8List>('read');
            if (data != null && data.length >= 2) onBlock('sys', _pcm16(data));
          });
        } catch (e) {
          problems.add('Không thu được âm thanh hệ thống: $e');
        }
      } else if (Platform.isAndroid) {
        try {
          final isSupported = await _android.invokeMethod<bool>('isSupported') ?? false;
          if (isSupported) {
            _sysRunning = true;
            _sysPoll = Timer.periodic(const Duration(milliseconds: 50), (_) async {
              final data = await _android.invokeMethod<Uint8List>('readPlayback');
              if (data != null && data.length >= 2) onBlock('sys', _pcm16(data));
            });
          } else {
            problems.add('Thu âm thanh ứng dụng (Playback) yêu cầu Android 10 trở lên.');
          }
        } catch (e) {
          problems.add('Lỗi kích hoạt thu âm thanh Android: $e');
        }
      } else {
        problems.add('Thu âm thanh hệ thống chưa hỗ trợ trên nền tảng này.');
      }
    }
    if (wanted.contains('mic')) {
      try {
        if (!await _recorder.hasPermission()) {
          final status = await Permission.microphone.request();
          if (!status.isGranted && !await _recorder.hasPermission()) {
            throw 'chưa được cấp quyền micro';
          }
        }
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
      try {
        if (Platform.isWindows) {
          await _win.invokeMethod('stop');
        } else if (Platform.isAndroid) {
          await _android.invokeMethod('stopPlayback');
        }
      } catch (_) {}
      _sysRunning = false;
    }
  }
}
