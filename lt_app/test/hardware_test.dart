import 'package:flutter_test/flutter_test.dart';
import 'package:live_translation/core/system/hardware.dart';

HardwareInfo hw(double ram, {List<String> gpus = const [], double? disk = 100, double? free = 6}) =>
    HardwareInfo(totalRamGb: ram, freeRamGb: free, gpus: gpus, freeDiskGb: disk, cores: 8);

void main() {
  test('parses PowerShell output', () {
    final h = HardwareInfo.parseWindows({
      'totalKb': 16777216, 'freeKb': 4194304, 'cpu': 'Intel Core i5 ', 'cores': 12,
      'gpus': ['NVIDIA GeForce RTX 3060', 'Intel UHD'], 'diskFree': 107374182400, 'os': 'Windows 11 Pro',
    });
    expect(h.totalRamGb, closeTo(16, 0.01));
    expect(h.freeRamGb, closeTo(4, 0.01));
    expect(h.cpuName, 'Intel Core i5');
    expect(h.hasNvidia, isTrue);
    expect(h.freeDiskGb, closeTo(100, 0.01));
  });

  test('a single GPU comes as a string, a missing disk as null', () {
    final h = HardwareInfo.parseWindows({'totalKb': 8388608, 'gpus': 'Intel UHD', 'diskFree': null});
    expect(h.gpus, ['Intel UHD']);
    expect(h.freeDiskGb, isNull);
  });

  test('parses /proc/meminfo', () {
    final (t, a) = HardwareInfo.parseMeminfo('MemTotal:        7864320 kB\nMemFree: 1 kB\nMemAvailable:    3932160 kB\n');
    expect(t, closeTo(7.5, 0.01));
    expect(a, closeTo(3.75, 0.01));
  });

  test('recommendation follows RAM', () {
    expect(recommend(hw(4), mobile: false).canRunLocalLlm, isFalse);
    expect(recommend(hw(8), mobile: false).whisper, 'base.en');
    expect(recommend(hw(16), mobile: false).whisper, 'small.en');
    final big = recommend(hw(32, gpus: ['NVIDIA RTX 4090']), mobile: false);
    expect(big.whisper, 'distil-large-v3.5');
    expect(big.tier, contains('NVIDIA'));
  });

  test('phones never get a local LLM and warn about low disk / RAM', () {
    expect(recommend(hw(6), mobile: true).canRunLocalLlm, isFalse);
    expect(recommend(hw(3), mobile: true).whisper, 'tiny');
    final r = recommend(hw(16, disk: 2, free: 1), mobile: false);
    expect(r.notes.length, 2);
  });

  test('unreadable RAM gives no recommendation instead of a guess', () {
    expect(recommend(const HardwareInfo(), mobile: false).whisper, '');
  });

  test('real detection on this machine returns something sane', () async {
    final h = await HardwareInfo.detect();
    expect(h.cores, greaterThan(0));
    // ignore: avoid_print
    print('${h.os} | RAM ${h.totalRamGb} (free ${h.freeRamGb}) | ${h.cpuName} | GPU ${h.gpus} | disk ${h.freeDiskGb}');
  });
}
