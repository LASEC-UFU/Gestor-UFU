import 'package:flutter/material.dart';

class ContasActionsToggle extends StatelessWidget {
  const ContasActionsToggle({
    required this.visible,
    required this.onPressed,
    super.key,
  });

  final bool visible;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: visible,
    child: IconButton(
      tooltip: visible ? 'Recolher barra de ações' : 'Mostrar barra de ações',
      onPressed: onPressed,
      icon: Icon(visible ? Icons.expand_less : Icons.expand_more),
    ),
  );
}

class ContasHeaderModes extends StatelessWidget {
  const ContasHeaderModes({
    required this.editing,
    required this.onChanged,
    super.key,
  });

  final bool editing;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
    segments: const [
      ButtonSegment(
        value: false,
        icon: Icon(Icons.visibility_outlined, size: 17),
        label: Text('Visualização'),
      ),
      ButtonSegment(
        value: true,
        icon: Icon(Icons.edit_outlined, size: 17),
        label: Text('Edição'),
      ),
    ],
    selected: {editing},
    showSelectedIcon: false,
    onSelectionChanged: onChanged == null
        ? null
        : (selection) => onChanged!(selection.single),
    style: ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      side: const WidgetStatePropertyAll(BorderSide(color: Color(0xFFCEDBF0))),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xFF0759D5)
            : const Color(0xFFF7F9FF),
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? const Color(0xFF8A99AF)
            : states.contains(WidgetState.selected)
            ? Colors.white
            : const Color(0xFF243D68),
      ),
    ),
  );
}

class ContasWalletIcon extends StatelessWidget {
  const ContasWalletIcon({super.key, this.size = 46});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _WalletPainter()),
    ),
  );
}

class _WalletPainter extends CustomPainter {
  const _WalletPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    final paint = Paint()..color = const Color(0xFF164991);
    canvas.drawPath(
      Path()
        ..moveTo(7, 11)
        ..lineTo(34, 4)
        ..quadraticBezierTo(39, 3, 39, 8)
        ..lineTo(39, 16)
        ..lineTo(7, 16)
        ..close(),
      paint,
    );
    paint.color = const Color(0xFF0759D5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(4, 13, 40, 30),
        const Radius.circular(6),
      ),
      paint,
    );
    paint.color = const Color(0xFF174A96);
    canvas.drawPath(
      Path()
        ..moveTo(44, 23)
        ..lineTo(33, 23)
        ..arcToPoint(
          const Offset(33, 35),
          radius: const Radius.circular(6),
          clockwise: false,
        )
        ..lineTo(44, 35)
        ..close(),
      paint,
    );
    paint.color = Colors.white;
    canvas.drawCircle(const Offset(35, 29), 2, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WalletPainter oldDelegate) => false;
}
