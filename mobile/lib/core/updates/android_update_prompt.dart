import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'android_update.dart';

class AndroidUpdatePrompt with WidgetsBindingObserver {
  AndroidUpdatePrompt(
    this.navigator,
    this.messenger, {
    this.updates = const AndroidUpdateService(),
  });

  final GlobalKey<NavigatorState> navigator;
  final GlobalKey<ScaffoldMessengerState> messenger;
  final AndroidUpdateService updates;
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
      final update = await updates.findUpdate();
      if (!_active) return;
      if (update == null) {
        if (manual) _message('Nenhuma versão mais recente disponível.');
        return;
      }
      final context = navigator.currentState?.overlay?.context;
      final state = WidgetsBinding.instance.lifecycleState;
      if (context == null ||
          !context.mounted ||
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
            'A versão ${update.version} do Gestor UFU está disponível. '
            'O aplicativo baixa o APK e abre a confirmação de instalação do Android. Seus dados são mantidos.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Mais tarde'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Baixar e atualizar'),
            ),
          ],
        ),
      );
      if (!_active || download != true) return;
      await _download(update);
    } catch (_) {
      if (manual && _active) {
        _message('Não foi possível verificar atualizações agora.');
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _download(AndroidUpdate update) async {
    final context = navigator.currentState?.overlay?.context;
    if (context == null || !_active) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AndroidDownloadDialog(update: update, updates: updates),
    );
  }
}

class AndroidDownloadDialog extends StatefulWidget {
  const AndroidDownloadDialog({
    super.key,
    required this.update,
    required this.updates,
  });
  final AndroidUpdate update;
  final AndroidUpdateService updates;
  @override
  State<AndroidDownloadDialog> createState() => _AndroidDownloadDialogState();
}

class _AndroidDownloadDialogState extends State<AndroidDownloadDialog>
    with WidgetsBindingObserver {
  File? _apk;
  bool _busy = true, _permission = false;
  int _received = 0, _total = 0, _lastProgress = 0;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _permission && !_busy) {
      unawaited(_resumeInstall());
    }
  }

  Future<void> _resumeInstall() async {
    try {
      if (await widget.updates.canInstall() && mounted && !_busy) await _run();
    } catch (_) {
      /* The explicit Instalar button remains available. */
    }
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
      _permission = false;
    });
    try {
      _apk ??= await widget.updates.download(
        widget.update,
        onProgress: (received, total) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (!mounted || received != total && now - _lastProgress < 100) {
            return;
          }
          _lastProgress = now;
          setState(() {
            _received = received;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      final outcome = await widget.updates.install(_apk!);
      if (!mounted) return;
      if (outcome == AndroidInstallOutcome.installerOpened) {
        Navigator.pop(context);
      } else {
        setState(() => _permission = true);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is PlatformException
              ? error.message ?? 'Não foi possível iniciar a instalação.'
              : error is FormatException
              ? error.message
              : error is HttpException
              ? error.message
              : 'Não foi possível baixar a atualização. Confira sua conexão e tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      icon: Icon(
        _permission
            ? Icons.install_mobile_rounded
            : Icons.system_update_rounded,
      ),
      title: Text(
        _permission
            ? 'Permita a instalação'
            : 'Atualizando para ${widget.update.version}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_permission)
            const Text(
              'Ative “Permitir desta fonte” para o Gestor UFU na tela do Android. Ao voltar, a instalação continua; você também pode tocar em Instalar.',
            )
          else if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
          else ...[
            LinearProgressIndicator(
              value: _total > 0
                  ? (_received / _total).clamp(0, 1).toDouble()
                  : null,
            ),
            const SizedBox(height: 12),
            Text(
              _total > 0
                  ? '${(_received / _total * 100).clamp(0, 100).round()}% baixado'
                  : 'Baixando e conferindo o APK…',
            ),
          ],
        ],
      ),
      actions: [
        if (!_busy)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        if (!_busy && (_permission || _error != null))
          FilledButton(
            onPressed: _run,
            child: Text(_permission ? 'Instalar' : 'Tentar novamente'),
          ),
      ],
    ),
  );
}
