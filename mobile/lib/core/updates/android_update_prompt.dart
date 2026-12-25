import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'android_update.dart';

class AndroidUpdatePrompt with WidgetsBindingObserver {
  AndroidUpdatePrompt(
    this.navigator,
    this.messenger, {
    AndroidUpdateService updates = const AndroidUpdateService(),
  }) : _updates = updates;

  final GlobalKey<NavigatorState> navigator;
  final GlobalKey<ScaffoldMessengerState> messenger;
  final AndroidUpdateService _updates;
  final _announced = <String>{};
  DateTime? _lastCheck;
  bool _checking = false;
  bool _active = false;

  void start() {
    _active = true;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  void dispose() {
    _active = false;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  void checkManually() => unawaited(_check(manual: true));

  void _message(String message) {
    messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _check({bool manual = false}) async {
    if (!_active) return;
    if (_checking) {
      if (manual) _message('Verificando se há atualizações…');
      return;
    }
    final now = DateTime.now();
    final lastCheck = _lastCheck;
    if (!manual &&
        lastCheck != null &&
        now.difference(lastCheck) < const Duration(minutes: 5)) {
      return;
    }
    _lastCheck = now;
    _checking = true;
    try {
      final update = await _updates.findUpdate();
      if (!_active) return;
      if (update == null) {
        if (manual) _message('Nenhuma versão mais recente disponível.');
        return;
      }
      final context = navigator.currentState?.overlay?.context;
      final state = WidgetsBinding.instance.lifecycleState;
      if (context == null ||
          (state != null && state != AppLifecycleState.resumed)) {
        _lastCheck = null;
        return;
      }
      if (!_announced.add(update.version) && !manual) return;

      final download = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Atualização disponível'),
          content: Text(
            'A versão ${update.version} do Gestor UFU está disponível no GitHub. '
            'Depois de baixar o APK, abra o arquivo para iniciar a instalação pelo Android.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Mais tarde'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Baixar APK'),
            ),
          ],
        ),
      );
      if (!_active || download != true) return;
      await _download(update);
    } catch (_) {
      if (manual && _active)
        _message('Não foi possível verificar atualizações agora.');
    } finally {
      _checking = false;
    }
  }

  Future<void> _download(AndroidUpdate update) async {
    try {
      if (await launchUrl(
        update.download,
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // The system may not have a browser available.
    }
    if (_active) _message('Não foi possível abrir o download.');
  }
}
