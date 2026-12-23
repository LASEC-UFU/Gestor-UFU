import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

final class ScanPairingPage extends StatefulWidget {
  const ScanPairingPage({super.key});
  @override
  State<ScanPairingPage> createState() => _ScanPairingPageState();
}

final class _ScanPairingPageState extends State<ScanPairingPage> {
  final _scanner = MobileScannerController();
  bool _done = false;
  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ler QR do computador')),
    body: MobileScanner(
      controller: _scanner,
      onDetect: (capture) {
        if (_done) return;
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value == null || !value.startsWith('gestor-ufu://pair?'))
            continue;
          _done = true;
          _scanner.stop();
          Navigator.pop(context, value);
          break;
        }
      },
    ),
  );
}
