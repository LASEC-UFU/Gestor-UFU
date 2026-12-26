import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../remote_api.dart';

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
      // the returned document locally and has no channel to the host.
      final html = await widget.api.contasPanel();
      if (!mounted) return;
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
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
        Padding(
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
