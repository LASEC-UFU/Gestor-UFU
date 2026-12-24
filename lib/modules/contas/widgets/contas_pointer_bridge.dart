import 'package:flutter/material.dart';

/// Receives the gesture before it depends on WebView's cached cursor position.
/// Raw pointer events still reach the child (text selection, menus and scroll).
class ContasPointerBridge extends StatefulWidget {
  const ContasPointerBridge({
    super.key,
    required this.child,
    required this.onDoubleTap,
  });

  final Widget child;
  final void Function(Offset position, Size viewport) onDoubleTap;

  @override
  State<ContasPointerBridge> createState() => _ContasPointerBridgeState();
}

class _ContasPointerBridgeState extends State<ContasPointerBridge> {
  Offset? _position;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: (details) => _position = details.localPosition,
      onDoubleTapCancel: () => _position = null,
      onDoubleTap: () {
        final position = _position;
        _position = null;
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        if (position != null && size.isFinite && !size.isEmpty) {
          widget.onDoubleTap(position, size);
        }
      },
      child: widget.child,
    ),
  );
}
