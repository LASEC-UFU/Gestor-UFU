import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_backends.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_mcp_server.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_settings.dart';

void main() {
  for (final provider in [AgentProvider.claude, AgentProvider.chatgpt]) {
    group('${provider.name} browser login', () {
      late Directory temp;
      late CliAgentBackend backend;

      setUp(() async {
        temp = await Directory.systemTemp.createTemp('gestor_login_test_');
        final script = File('${temp.path}/login.cmd');
        await script.writeAsString(
          '@echo off\r\necho waiting-for-login\r\nping -n 30 127.0.0.1 >nul\r\n',
        );
        final mcp = AgentMcpServer((_, _) async => '{}');
        backend = provider == AgentProvider.claude
            ? ClaudeCliBackend(mcp: mcp, configuredPath: script.path, model: '')
            : CodexCliBackend(mcp: mcp, configuredPath: script.path, model: '');
      });

      tearDown(() async {
        backend.cancelLogin();
        await backend.dispose();
        await temp.delete(recursive: true);
      });

      test('cancels a CLI waiting indefinitely for authentication', () async {
        var receivedOutput = false;
        final login = backend.loginWithBrowser((line) {
          if (line.contains('waiting-for-login')) {
            receivedOutput = true;
            backend.cancelLogin();
          }
        });
        await expectLater(
          login.timeout(const Duration(seconds: 10)),
          throwsA(isA<AgentException>()),
        );
        expect(receivedOutput, isTrue);
      });

      test('cancels even while the CLI process is starting', () async {
        final login = backend.loginWithBrowser((_) {});
        backend.cancelLogin();
        await expectLater(
          login.timeout(const Duration(seconds: 10)),
          throwsA(isA<AgentException>()),
        );
      });
    }, skip: !Platform.isWindows);
  }
}
