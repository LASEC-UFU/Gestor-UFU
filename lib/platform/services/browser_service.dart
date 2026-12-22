import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:puppeteer/puppeteer.dart';

/// Navegadores controlados pelo Gestor (Edge/Chrome via puppeteer) —
/// docs/arquitetura/decisoes.md, D5.
///
/// Cada uso tem o SEU perfil (pasta própria: logins e sessão independentes):
/// Portal do Docente, SEI dos Planos de Ensino, SEI dos Planos de Trabalho e
/// da Progressão, navegador do Agente. O serviço apenas acha o navegador,
/// abre com o perfil e conecta — ou reconecta, se aquele perfil já estiver
/// aberto (ex.: o Gestor foi reiniciado).
///
/// O Edge repassa a execução para outro processo, então o puppeteer não
/// consegue ler o endereço de depuração do processo que lançou. Por isso o
/// navegador é iniciado aqui e a conexão usa o arquivo `DevToolsActivePort`
/// que ele grava no perfil.
class BrowserService {
  const BrowserService._();

  /// Pasta de perfil em %LOCALAPPDATA%\GestorUFU\<name> (padrão das
  /// automações; os nomes existentes não mudam para manter os logins).
  static String localProfile(String name) => p.join(
    Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path,
    'GestorUFU',
    name,
  );

  /// Edge (preferido) ou Chrome instalado.
  static Future<String?> findExecutable() async {
    final programFiles = Platform.environment['PROGRAMFILES'] ?? '';
    final programFilesX86 = Platform.environment['PROGRAMFILES(X86)'] ?? '';
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final candidates = [
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
      r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
      p.join(programFilesX86, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
      p.join(programFiles, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
      p.join(programFiles, 'Google', 'Chrome', 'Application', 'chrome.exe'),
      p.join(programFilesX86, 'Google', 'Chrome', 'Application', 'chrome.exe'),
      p.join(localAppData, 'Google', 'Chrome', 'Application', 'chrome.exe'),
    ];
    for (final candidate in candidates) {
      if (await File(candidate).exists()) return candidate;
    }
    return null;
  }

  /// Abre (ou reconecta) o navegador do perfil [profileDir].
  static Future<Browser> open({
    required String profileDir,
    bool headless = false,
  }) async {
    await Directory(profileDir).create(recursive: true);
    final portFile = File(p.join(profileDir, 'DevToolsActivePort'));
    final existing = await _tryConnect(portFile);
    if (existing != null) return existing;
    // O navegador deste perfil ainda pode estar aberto e apenas lento para
    // responder (muitas abas/janelas de editor). Apagar o arquivo de porta e
    // abrir de novo o mesmo perfil não libera outra porta e deixa o Gestor
    // sem conexão; tente de novo com mais tempo antes.
    if (await _portaAtiva(portFile)) {
      final retry = await _tryConnect(
        portFile,
        timeout: const Duration(seconds: 30),
      );
      if (retry != null) return retry;
      throw StateError(
        'O navegador da automação está aberto, mas não respondeu. Se alguma '
        'aba mostra um aviso do site (alerta), clique em OK; feche as janelas '
        'extras (por exemplo, editores do SEI) e tente de novo.',
      );
    }
    final exe = await findExecutable();
    if (exe == null) {
      throw StateError('Não encontrei o Microsoft Edge nem o Google Chrome.');
    }
    try {
      if (await portFile.exists()) await portFile.delete();
    } catch (_) {}
    await Process.start(exe, [
      '--remote-debugging-port=0',
      '--user-data-dir=$profileDir',
      '--no-first-run',
      '--no-default-browser-check',
      '--start-maximized',
      if (headless) '--headless=new',
      'about:blank',
    ], mode: ProcessStartMode.detached);
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final browser = await _tryConnect(portFile);
      if (browser != null) return browser;
    }
    throw StateError(
      'O navegador abriu, mas não liberou a conexão de automação. Feche as '
      'janelas deste navegador e tente de novo.',
    );
  }

  /// Primeira aba do navegador (cria uma se não houver).
  static Future<Page> firstPage(Browser browser) async {
    final pages = await browser.pages;
    return pages.isEmpty ? await browser.newPage() : pages.first;
  }

  /// O endereço do arquivo de porta ainda responde (navegador vivo)?
  static Future<bool> _portaAtiva(File portFile) async {
    try {
      if (!await portFile.exists()) return false;
      final port = int.tryParse((await portFile.readAsLines()).first.trim());
      if (port == null) return false;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 3);
      try {
        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:$port/json/version'),
        );
        final response = await request.close().timeout(
          const Duration(seconds: 5),
        );
        await response.drain<void>();
        return response.statusCode == 200;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return false;
    }
  }

  static Future<Browser?> _tryConnect(
    File portFile, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    try {
      if (!await portFile.exists()) return null;
      final lines = await portFile.readAsLines();
      if (lines.length < 2 || int.tryParse(lines.first.trim()) == null) {
        return null;
      }
      return await puppeteer
          .connect(
            browserWsEndpoint:
                'ws://127.0.0.1:${lines.first.trim()}${lines[1].trim()}',
            defaultViewport: null,
          )
          .timeout(timeout);
    } catch (_) {
      return null;
    }
  }
}
