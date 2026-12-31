import 'dart:io';
import 'dart:ffi' hide Size;
import 'package:ffi/ffi.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart'
    show
        GetDoubleClickTime,
        GetForegroundWindow,
        GetWindowThreadProcessId,
        GetCurrentProcessId,
        GetAsyncKeyState,
        VK_MENU,
        VK_SHIFT,
        VK_CONTROL,
        VK_LWIN,
        VK_RWIN;

/// Uses the Windows click interval rather than Flutter's fixed 300 ms gesture.
/// Listener leaves the child's native mouse events and text selection intact.
class ContasPointerBridge extends StatefulWidget {
  const ContasPointerBridge({
    super.key,
    required this.child,
    required this.onDoubleTap,
    this.onMouse,
    this.doubleClickInterval,
    this.onDiagnostic,
    this.isForegroundApp,
  });

  final Widget child;
  final void Function(Offset position, Size viewport) onDoubleTap;
  final void Function(String phase, Offset position, Size viewport)? onMouse;
  final Duration? doubleClickInterval;
  final ValueChanged<Map<String, Object?>>? onDiagnostic;
  final bool Function()? isForegroundApp;
  static bool ownsForegroundWindow() {
    if (!Platform.isWindows) return false;
    final processId = calloc<Uint32>();
    try {
      GetWindowThreadProcessId(GetForegroundWindow(), processId);
      return processId.value == GetCurrentProcessId();
    } finally {
      calloc.free(processId);
    }
  }

  static Duration get systemDoubleClickInterval =>
      Duration(milliseconds: Platform.isWindows ? GetDoubleClickTime() : 500);

  static String? zoomAction(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        !keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isMetaPressed) {
      return null;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      return 'zoomIn';
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      return 'zoomOut';
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      return 'zoomReset';
    }
    return null;
  }

  static Map<String, Object> wheelPayload(
    PointerScrollEvent event,
    Size viewport, {
    bool Function(int virtualKey)? isKeyPressed,
  }) {
    final keys = HardwareKeyboard.instance;
    bool pressed(int key, bool fallback) =>
        isKeyPressed?.call(key) ??
        (Platform.isWindows ? (GetAsyncKeyState(key) & 0x8000) != 0 : fallback);
    return {
      'x': event.localPosition.dx,
      'y': event.localPosition.dy,
      'width': viewport.width,
      'height': viewport.height,
      'deltaX': event.scrollDelta.dx,
      'deltaY': event.scrollDelta.dy,
      'altKey': pressed(VK_MENU, keys.isAltPressed),
      'shiftKey': pressed(VK_SHIFT, keys.isShiftPressed),
      'ctrlKey': pressed(VK_CONTROL, keys.isControlPressed),
      'metaKey':
          pressed(VK_LWIN, keys.isMetaPressed) ||
          pressed(VK_RWIN, keys.isMetaPressed),
    };
  }

  @override
  State<ContasPointerBridge> createState() => _ContasPointerBridgeState();
}

class _ContasPointerBridgeState extends State<ContasPointerBridge>
    with WidgetsBindingObserver {
  PointerDownEvent? _down;
  ({Offset position, Duration time})? _previous;
  bool _moved = false;
  static const _slop = 8.0;
  void _trace(String phase, [PointerEvent? event]) =>
      widget.onDiagnostic?.call({
        'phase': phase,
        'pointer': event?.pointer,
        'buttons': event?.buttons,
        'timeUs': event?.timeStamp.inMicroseconds,
        'x': event?.localPosition.dx,
        'y': event?.localPosition.dy,
        'downPointer': _down?.pointer,
        'previousUs': _previous?.time.inMicroseconds,
      });

  void _reset() {
    if (_down?.kind == PointerDeviceKind.mouse) {
      widget.onMouse?.call('cancel', Offset.zero, Size.zero);
    }
    _down = null;
    _previous = null;
    _moved = false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _trace('lifecycle:${state.name}');
    // WebView2 takes keyboard focus inside the same top-level window on each
    // mouse down. Flutter emits inactive even though the app is foreground.
    if (state == AppLifecycleState.inactive &&
        (widget.isForegroundApp?.call() ??
            ContasPointerBridge.ownsForegroundWindow())) {
      return;
    }
    if (state != AppLifecycleState.resumed) _reset();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _trace('down', event);
        if (event.buttons != kPrimaryMouseButton) {
          _reset();
          return;
        }
        _down = event;
        _moved = false;
        final keys = HardwareKeyboard.instance;
        if (event.kind == PointerDeviceKind.mouse &&
            !keys.isShiftPressed &&
            !keys.isControlPressed &&
            !keys.isMetaPressed) {
          widget.onMouse?.call(
            'down',
            event.localPosition,
            constraints.biggest,
          );
        }
      },
      onPointerMove: (event) {
        if (_down?.pointer == event.pointer &&
            event.kind == PointerDeviceKind.mouse) {
          widget.onMouse?.call(
            'move',
            event.localPosition,
            constraints.biggest,
          );
        }
        if (_down?.pointer == event.pointer &&
            (event.localPosition - _down!.localPosition).distance > _slop) {
          _moved = true;
          _trace('drag', event);
          _previous = null;
        }
      },
      onPointerCancel: (event) {
        _trace('cancel', event);
        _reset();
      },
      onPointerSignal: (event) {
        _trace('signal', event);
        _reset();
      },
      onPointerUp: (event) {
        _trace('up', event);
        final down = _down;
        if (down == null || down.pointer != event.pointer) return;
        if (down.kind == PointerDeviceKind.mouse) {
          widget.onMouse?.call('up', event.localPosition, constraints.biggest);
        }
        _down = null;
        if (_moved ||
            (event.localPosition - down.localPosition).distance > _slop ||
            event.timeStamp - down.timeStamp >
                const Duration(milliseconds: 500)) {
          _previous = null;
          return;
        }
        final previous = _previous;
        final interval =
            widget.doubleClickInterval ??
            ContasPointerBridge.systemDoubleClickInterval;
        final elapsed = previous == null
            ? Duration.zero
            : down.timeStamp - previous.time;
        if (previous != null &&
            elapsed >= Duration.zero &&
            elapsed <= interval &&
            (down.localPosition - previous.position).distance <= _slop) {
          _previous = null;
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          if (size.isFinite && !size.isEmpty) {
            widget.onDoubleTap(previous.position, size);
          }
        } else {
          _previous = (position: down.localPosition, time: down.timeStamp);
        }
      },
      child: widget.child,
    ),
  );
}
