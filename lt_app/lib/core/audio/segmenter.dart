import 'dart:math';
import 'dart:typed_data';

import '../config/config.dart';

/// Maps an int16 RMS to 0..1 on a decibel scale (-66 dB..-6 dB), so quiet speech still moves a meter
/// (a linear scale barely shows it).
double levelMeter(double rms) => rms <= 1 ? 0 : ((20 * log(rms / 32768) / ln10 + 66) / 60).clamp(0.0, 1.0);

/// Brings quiet speech up to a level Whisper handles well: if the loudest sample is low, amplify (at most
/// [maxGain] times) towards [target]. Loud audio is returned unchanged.
Int16List normalizeGain(Int16List samples, {double target = 20000, double maxGain = 8}) {
  var peak = 0;
  for (final v in samples) {
    final a = v < 0 ? -v : v;
    if (a > peak) peak = a;
  }
  if (peak == 0) return samples;
  final gain = (target / peak).clamp(1.0, maxGain);
  if (gain < 1.2) return samples;
  final out = Int16List(samples.length);
  for (var i = 0; i < samples.length; i++) {
    out[i] = (samples[i] * gain).round().clamp(-32768, 32767);
  }
  return out;
}

class Segment {
  Segment(this.samples, this.start, {this.rms = 0});
  final Int16List samples;
  final double start;

  /// RMS of the audio as captured (before any later gain boost), 0 if unknown. A far-away voice or room
  /// chatter is much quieter than someone speaking to the phone, which lets us drop it.
  final double rms;
}

/// RMS of an int16 buffer.
double rmsOf(Int16List s) {
  if (s.isEmpty) return 0;
  var sum = 0.0;
  for (final v in s) {
    sum += v * v;
  }
  return sqrt(sum / s.length);
}

/// Energy-based voice activity detection (VAD) for one stream: cuts speech into segments on silence.
class Segmenter {
  Segmenter(
    this._clock, {
    this.speechRms = 250,
    this.adaptive = false,
    this.endSilenceSec = 0.8,
    this.minSpeechSec = 0.3,
    this.maxSegmentSec = 10.0,
  });

  final Stopwatch _clock;
  double speechRms;

  /// Follow the room's noise: the speech threshold rises to 3x the measured background level (never
  /// above 3x [speechRms]), so a noisy room does not trigger on every sound.
  final bool adaptive;

  /// Silence duration in seconds required to cut and finalize a sentence segment.
  /// (Độ trễ im lặng VAD, e.g. 0.8s - 1.0s).
  final double endSilenceSec;

  /// Minimum speech duration in seconds to accept as a valid utterance (avoids tiny noise fragments).
  final double minSpeechSec;

  /// Maximum duration in seconds for one continuous segment before forcing a cut.
  final double maxSegmentSec;

  var _noise = 0.0;
  static const _warmupBlocks = 8;
  final _warmup = <double>[];

  final _preroll = <Int16List>[]; // ~300 ms kept before speech starts
  var _buf = <Int16List>[];
  var _active = false;
  var _silence = 0;
  var _start = 0.0;
  var _lastBlock = Duration.zero;
  /// RMS of the most recent block, for the level meter.
  double lastRms = 0;
  final _loudTimes = <double>[]; // seconds at which loud blocks arrived (for echo detection)

  double _rms(Int16List b) {
    if (b.isEmpty) return 0;
    var sum = 0.0;
    for (final v in b) {
      sum += v * v;
    }
    return sqrt(sum / b.length);
  }

  Segment? feed(Int16List block) {
    _lastBlock = _clock.elapsed;
    lastRms = _rms(block);
    var threshold = speechRms;
    if (adaptive) {
      if (_warmup.length < _warmupBlocks) {
        // first ~0.8 s: just listen to the room (30th percentile = background even if someone talks a bit)
        _warmup.add(lastRms);
        if (_warmup.length == _warmupBlocks) _noise = (List.of(_warmup)..sort())[(_warmupBlocks * 0.3).floor()];
        _preroll.add(block);
        if (_preroll.length > 3) _preroll.removeAt(0);
        return null;
      }
      // follow the background: drops quickly when it gets quieter, rises slowly (speech barely moves it)
      _noise += (lastRms - _noise) * (lastRms < _noise ? 0.3 : 0.01);
      // Adaptive threshold: tracks background noise, but allows quiet speech in quiet environments
      threshold = (_noise * 2.2).clamp(min(35.0, speechRms * 0.5), speechRms * 2.5);
    }
    final loud = lastRms > threshold;
    if (loud) {
      final now = _clock.elapsedMilliseconds / 1000;
      _loudTimes.add(now);
      while (_loudTimes.isNotEmpty && _loudTimes.first < now - 60) {
        _loudTimes.removeAt(0);
      }
    }
    if (!_active) {
      if (loud) {
        _active = true;
        _start = _clock.elapsedMilliseconds / 1000;
        _buf = [..._preroll, block];
        _bufRms
          ..clear()
          ..addAll([..._preroll.map(_rms), lastRms]);
        _silence = 0;
      } else {
        _preroll.add(block);
        if (_preroll.length > 3) _preroll.removeAt(0);
      }
      return null;
    }
    _buf.add(block);
    _bufRms.add(lastRms);
    _silence = loud ? 0 : _silence + block.length;
    final total = _buf.fold<int>(0, (a, b) => a + b.length);
    if (_silence >= endSilenceSec * sampleRate) return _finish();
    // Long sentence: do not wait for the hard limit. Once past [_softFraction] of it, a short breath
    // pause (not a full end-of-sentence silence) is a better place to cut than the middle of a word.
    if (total >= maxSegmentSec * _softFraction * sampleRate && _silence >= _softSilenceSec * sampleRate) {
      return _finish();
    }
    if (total >= maxSegmentSec * sampleRate) return _cutAtQuietest();
    return null;
  }

  static const _softFraction = 0.6;
  static const _softSilenceSec = 0.2;
  final _bufRms = <double>[]; // RMS of every block in [_buf], to find the quietest place to cut

  /// Hard limit reached while still talking: cut where the audio was quietest in the last quarter of the
  /// segment (a gap between words) and carry the rest over into the next segment, instead of chopping
  /// through the middle of a word.
  Segment? _cutAtQuietest() {
    final n = _buf.length;
    if (n < 4) return _finish();
    final from = (n * 0.75).floor().clamp(1, n - 1);
    var best = from;
    for (var i = from; i < n - 1; i++) {
      if (_bufRms[i] <= _bufRms[best]) best = i;
    }
    final cut = best + 1; // blocks [0, cut) go out, [cut, n) stay
    final head = _buf.sublist(0, cut);
    final tail = _buf.sublist(cut);
    final tailRms = _bufRms.sublist(cut);
    final audio = _join(head);
    final start = _start;
    _start = start + audio.length / sampleRate;
    _buf = tail;
    _bufRms
      ..clear()
      ..addAll(tailRms);
    _silence = 0;
    return Segment(audio, start, rms: rmsOf(audio));
  }

  static Int16List _join(List<Int16List> blocks) {
    final total = blocks.fold<int>(0, (a, b) => a + b.length);
    final audio = Int16List(total);
    var o = 0;
    for (final b in blocks) {
      audio.setRange(o, o + b.length, b);
      o += b.length;
    }
    return audio;
  }

  /// True if this stream carried loud audio at any point in [from, to] seconds.
  bool wasLoudBetween(double from, double to) => _loudTimes.any((t) => t >= from && t <= to);

  /// Ends the segment in progress (used when pausing, so stale audio is not glued to later speech).
  Segment? flush() => _active ? _finish() : null;

  /// Loopback delivers no data while nothing plays, so also end segments on wall-clock time.
  Segment? pollTimeout() {
    if (_active && (_clock.elapsed - _lastBlock).inMilliseconds > endSilenceSec * 1000) {
      return _finish();
    }
    return null;
  }

  Segment? _finish() {
    final audio = _join(_buf);
    final total = audio.length;
    final speech = total - _silence;
    final start = _start;
    _preroll.clear();
    _buf = [];
    _bufRms.clear();
    _active = false;
    _silence = 0;
    return speech < minSpeechSec * sampleRate ? null : Segment(audio, start, rms: rmsOf(audio));
  }
}
