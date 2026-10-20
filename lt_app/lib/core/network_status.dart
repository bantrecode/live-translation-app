import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Whether this device (computer or phone) can reach the internet right now. Decides online or offline
/// engines automatically: the app never waits on a dead connection, and goes back online by itself.
///
/// The operating system only says whether a network interface is up, which is not the same as having
/// internet (captive portal, router without uplink). So the OS signal triggers a real check: a tiny
/// request to a Google endpoint that answers HTTP 204.
class NetworkStatus {
  NetworkStatus({this.probeUrl = 'https://www.gstatic.com/generate_204', Future<bool> Function()? probe})
      : _customProbe = probe;

  final String probeUrl;
  final Future<bool> Function()? _customProbe; // for tests

  /// Current verdict; starts optimistic (online) until the first check finishes.
  final online = ValueNotifier<bool>(true);

  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _timer;
  var _disposed = false;

  Future<void> start() async {
    await check();
    try {
      _sub = Connectivity().onConnectivityChanged.listen((_) => check());
    } catch (_) {} // the periodic check below still works
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (_disposed) return;
    // check more often while offline so the app returns to online engines quickly
    _timer = Timer(Duration(seconds: online.value ? 60 : 8), () async {
      await check();
      _schedule();
    });
  }

  Future<bool> _reachable() async {
    if (_customProbe != null) return _customProbe();
    try {
      final interfaces = await Connectivity().checkConnectivity();
      if (interfaces.isEmpty || interfaces.every((r) => r == ConnectivityResult.none)) return false;
    } catch (_) {} // unknown: fall through to the real check
    try {
      final r = await http.get(Uri.parse(probeUrl)).timeout(const Duration(seconds: 4));
      return r.statusCode == 204 || r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Checks now and publishes the result.
  Future<bool> check() async {
    final ok = await _reachable();
    if (!_disposed) online.value = ok;
    return ok;
  }

  /// An online request just failed: assume offline right away (so the next sentences go straight to the
  /// offline engines) and verify in the background.
  void reportFailure() {
    online.value = false;
    unawaited(check().then((_) => _schedule()));
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _sub?.cancel();
  }
}
