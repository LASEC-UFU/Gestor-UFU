import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart'
    show GetCurrentProcessId, GetForegroundWindow, GetWindowThreadProcessId;

/// WebView2 can take keyboard focus without leaving this Windows process.
bool appOwnsForegroundWindow() {
  if (!Platform.isWindows) return false;
  final processId = calloc<Uint32>();
  try {
    GetWindowThreadProcessId(GetForegroundWindow(), processId);
    return processId.value == GetCurrentProcessId();
  } finally {
    calloc.free(processId);
  }
}
