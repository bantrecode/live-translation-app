import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Windows Job Object that kills its processes when this app ends (even if it crashes or is killed),
/// so the offline helpers (translator, llama-server) can never be left behind holding RAM.
class KillOnExit {
  static int? _job;

  static DynamicLibrary? _k32Lib;
  static DynamicLibrary get _k32 => _k32Lib ??= DynamicLibrary.open('kernel32.dll');

  static int Function(Pointer, Pointer<Utf16>)? _createJobFunc;
  static int _createJob(Pointer a, Pointer<Utf16> b) =>
      (_createJobFunc ??= _k32.lookupFunction<IntPtr Function(Pointer, Pointer<Utf16>), int Function(Pointer, Pointer<Utf16>)>('CreateJobObjectW'))(a, b);

  static int Function(int, int, Pointer, int)? _setInfoFunc;
  static int _setInfo(int a, int b, Pointer c, int d) =>
      (_setInfoFunc ??= _k32.lookupFunction<Int32 Function(IntPtr, Int32, Pointer, Uint32), int Function(int, int, Pointer, int)>('SetInformationJobObject'))(a, b, c, d);

  static int Function(int, int, int)? _openProcessFunc;
  static int _openProcess(int a, int b, int c) =>
      (_openProcessFunc ??= _k32.lookupFunction<IntPtr Function(Uint32, Int32, Uint32), int Function(int, int, int)>('OpenProcess'))(a, b, c);

  static int Function(int, int)? _assignFunc;
  static int _assign(int a, int b) =>
      (_assignFunc ??= _k32.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('AssignProcessToJobObject'))(a, b);

  static int Function(int)? _closeHandleFunc;
  static int _closeHandle(int a) =>
      (_closeHandleFunc ??= _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle'))(a);

  static int? _ensureJob() {
    if (!Platform.isWindows) return null;
    if (_job != null) return _job;
    try {
      final job = _createJob(nullptr, nullptr);
      if (job == 0) return null;
      // JOBOBJECT_EXTENDED_LIMIT_INFORMATION (x64: 144 bytes); LimitFlags sits at offset 16
      final info = calloc<Uint8>(144);
      info.cast<Uint32>()[4] = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
      final ok = _setInfo(job, 9, info, 144); // 9 = JobObjectExtendedLimitInformation
      calloc.free(info);
      if (ok == 0) {
        _closeHandle(job);
        return null;
      }
      return _job = job; // never closed on purpose: Windows closes it when the app ends
    } catch (_) {
      return null;
    }
  }

  /// Ties the process [pid] to this app's lifetime. Does nothing (returns false) on other platforms.
  static bool add(int pid) {
    if (!Platform.isWindows) return false;
    final job = _ensureJob();
    if (job == null) return false;
    const processSetQuota = 0x0100, processTerminate = 0x0001;
    final h = _openProcess(processSetQuota | processTerminate, 0, pid);
    if (h == 0) return false;
    final ok = _assign(job, h) != 0;
    _closeHandle(h);
    return ok;
  }
}
