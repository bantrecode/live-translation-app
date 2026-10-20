import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Windows Job Object that kills its processes when this app ends (even if it crashes or is killed),
/// so the offline helpers (translator, llama-server) can never be left behind holding RAM.
class KillOnExit {
  static int? _job;

  static final _k32 = DynamicLibrary.open('kernel32.dll');
  static final _createJob = _k32.lookupFunction<IntPtr Function(Pointer, Pointer<Utf16>), int Function(Pointer, Pointer<Utf16>)>('CreateJobObjectW');
  static final _setInfo = _k32.lookupFunction<Int32 Function(IntPtr, Int32, Pointer, Uint32), int Function(int, int, Pointer, int)>('SetInformationJobObject');
  static final _openProcess = _k32.lookupFunction<IntPtr Function(Uint32, Int32, Uint32), int Function(int, int, int)>('OpenProcess');
  static final _assign = _k32.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('AssignProcessToJobObject');
  static final _closeHandle = _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  static int? _ensureJob() {
    if (_job != null) return _job;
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
