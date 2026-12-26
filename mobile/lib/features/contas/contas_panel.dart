import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../remote_api.dart';
import '../navigation/module_shell.dart';

class ContasPanel extends StatefulWidget {
  const ContasPanel({super.key, required this.api, required this.onActions});

  final RemoteApi api;
  final VoidCallback onActions;

  @override
  State<ContasPanel> createState() => _ContasPanelState();
}

class _ContasPanelState extends State<ContasPanel> {
  WebViewController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _controller = null;
      _error = null;
    });
    try {
      // Only RemoteApi receives the machine credentials. The WebView renders
      // the returned document locally. Its only UI channel carries scroll
      // direction; it cannot execute commands or receive machine credentials.
      final html = await widget.api.contasPanel();
      if (!mounted) return;
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel(
        'ContasScroll',
        onMessageReceived: (message) {
          if (!mounted || !identical(_controller, controller)) return;
          if (message.message == 'down') {
            ModuleScrollScope.maybeOf(context)?.onScroll(32);
          }
          if (message.message == 'up') {
            ModuleScrollScope.maybeOf(context)?.onScroll(-32);
          }
        },
      );
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            if (!mounted || !identical(_controller, controller)) return;
            await controller.runJavaScript(r'''
              (() => {
                const grid = document.getElementById('grid');
                if (!grid || grid.dataset.mobileScrollBound) return;
                grid.dataset.mobileScrollBound = 'true';
                let previous = grid.scrollTop, height = grid.clientHeight;
                let distance = 0, direction = 0, sent = 0, lastSent = 0;
                grid.addEventListener('scroll', () => {
                  if (height !== grid.clientHeight) {
                    height = grid.clientHeight; previous = grid.scrollTop; distance = 0; return;
                  }
                  const delta = grid.scrollTop - previous; previous = grid.scrollTop;
                  if (!delta) return;
                  const next = Math.sign(delta);
                  if (next !== direction) { direction = next; distance = 0; }
                  distance += Math.abs(delta);
                  const now = performance.now();
                  if (distance >= 24 && (sent !== direction || now - lastSent > 180)) {
                    sent = direction; distance = 0; lastSent = now;
                    ContasScroll.postMessage(direction > 0 ? 'down' : 'up');
                  }
                }, {passive: true});
              })();
            ''');
          },
          onNavigationRequest: (_) => NavigationDecision.prevent,
          onWebResourceError: (error) {
            if (!mounted ||
                !identical(_controller, controller) ||
                error.isForMainFrame != true) {
              return;
            }
            setState(() => _error = 'Não foi possível exibir o painel.');
          },
        ),
      );
      if (!mounted) return;
      setState(() => _controller = controller);
      await controller.loadHtmlString(html, baseUrl: 'https://contas.invalid/');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is HttpException
            ? error.message
            : 'Não foi possível carregar as contas. Confira a conexão com o computador.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final error = _error;
    final loading = controller == null && error == null;
    return Column(
      children: [
        Offstage(
          offstage: !(ModuleScrollScope.maybeOf(context)?.headerShown ?? true),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton.outlined(
                  onPressed: loading ? null : _load,
                  tooltip: 'Atualizar contas',
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
                const SizedBox(width: 6),
                IconButton.outlined(
                  onPressed: widget.onActions,
                  tooltip: 'Ações do módulo',
                  icon: const Icon(Icons.more_horiz_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: switch ((controller, error)) {
            (_, final String message) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(message, textAlign: TextAlign.center),
              ),
            ),
            (final WebViewController view, null) => WebViewWidget(
              controller: view,
            ),
            _ => const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Carregando Contas Pessoais',
              ),
            ),
          },
        ),
      ],
    );
  }
}
