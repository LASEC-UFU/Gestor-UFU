import 'dart:async';

import 'package:gestor_ufu/data/services/ai_agent/agent_backends.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_mcp_server.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_settings.dart';
import 'package:gestor_ufu/platform/contracts/ai_text.dart';

/// Implementação de [AiTextService] com o provedor configurado na janela do
/// Agente de IA. Cada pedido usa um back-end novo, sem ferramentas e sem
/// histórico (pedido avulso), descartado ao final.
class AgentTextService implements BoundedAiTextService {
  const AgentTextService();

  @override
  Future<String> descricao() async {
    final settings = await AgentSettings.load();
    final provider = settings.provider;
    final mode = settings.mode;
    return '${provider.label} '
        '(${mode == AgentAuthMode.apiKey ? 'chave de API' : 'assinatura'})';
  }

  @override
  Future<String> gerar({required String sistema, required String prompt}) =>
      _gerar(sistema: sistema, prompt: prompt);

  @override
  Future<String> gerarLimitado({
    required String sistema,
    required String prompt,
    required Duration limite,
    Future<void>? cancelado,
  }) => _gerar(
    sistema: sistema,
    prompt: prompt,
    limite: limite,
    cancelado: cancelado,
  );

  Future<String> _gerar({
    required String sistema,
    required String prompt,
    Duration? limite,
    Future<void>? cancelado,
  }) async {
    // Conta selecionada na aba Agente (pode ser uma conta extra).
    final settings = await AgentSettings.load();
    final provider = settings.provider;
    final account = settings.selectedAccount;
    final mode = settings.mode;
    final model = settings.modelOf(account.id, provider, mode);
    Future<String> semFerramentas(
      String name,
      Map<String, dynamic> input,
    ) async => 'Ferramenta indisponível neste pedido.';

    AgentMcpServer? mcp;
    late AgentBackend backend;
    if (mode == AgentAuthMode.apiKey) {
      final key = await AgentSettings.readAccountApiKey(account.id);
      if (key == null) {
        throw AgentException(
          'Informe a chave de API do ${provider.label} na janela do Agente '
          'de IA.',
        );
      }
      backend = switch (provider) {
        AgentProvider.claude => ClaudeApiBackend(
          apiKey: key,
          model: model,
          callTool: semFerramentas,
        ),
        AgentProvider.chatgpt => OpenAiApiBackend(
          apiKey: key,
          model: model,
          callTool: semFerramentas,
        ),
        AgentProvider.gemini => GeminiApiBackend(
          apiKey: key,
          model: model,
          callTool: semFerramentas,
        ),
        AgentProvider.copilot => throw AgentException(
          'O GitHub Copilot funciona só com a assinatura (login GitHub).',
        ),
      };
    } else {
      mcp = AgentMcpServer(semFerramentas, toolFilter: const {});
      await mcp.start();
      final path = settings.cliPathFor(provider);
      backend = switch (provider) {
        AgentProvider.claude => ClaudeCliBackend(
          mcp: mcp,
          configuredPath: path,
          model: model,
        ),
        AgentProvider.chatgpt => CodexCliBackend(
          mcp: mcp,
          configuredPath: path,
          model: model,
        ),
        AgentProvider.gemini => GeminiCliBackend(
          mcp: mcp,
          configuredPath: path,
          model: model,
        ),
        AgentProvider.copilot => CopilotCliBackend(
          mcp: mcp,
          configuredPath: path,
          model: model,
        ),
      };
    }
    backend
      ..profileEnvironment = account.environment
      ..systemPrompt = sistema;

    try {
      return await runAgentTextRequest(
        backend,
        prompt,
        limite: limite,
        cancelado: cancelado,
        maxChars: limite == null ? null : 4000,
      );
    } finally {
      await mcp?.stop();
    }
  }
}

/// Execute one text-only request, with resource cleanup on every exit path.
Future<String> runAgentTextRequest(
  AgentBackend backend,
  String prompt, {
  Duration? limite,
  Future<void>? cancelado,
  int? maxChars,
}) async {
  backend
    ..access = AgentAccess.gestor
    ..allowNativeTools = false
    ..toolFilter = const {};
  final blocos = <StringBuffer>[StringBuffer()];
  var completed = false;
  var chars = 0;
  final rejected = Completer<void>();
  bool accept(String text) {
    chars += text.length;
    if (maxChars != null && chars > maxChars) {
      if (!rejected.isCompleted) {
        rejected.completeError(
          AgentException('Limite de resposta do diagnóstico excedido.'),
        );
      }
    }
    return !rejected.isCompleted;
  }

  try {
    final sending = backend.send(prompt, const [], (event) {
      switch (event) {
        case AgentTextEvent(:final text):
          if (!accept(text)) break;
          blocos
            ..add(StringBuffer(text))
            ..add(StringBuffer());
        case AgentTextDeltaEvent(:final text):
          if (!accept(text)) break;
          blocos.last.write(text);
        case AgentTextBreakEvent():
          if (blocos.last.isNotEmpty) blocos.add(StringBuffer());
        case AgentToolEvent():
          if (!rejected.isCompleted) {
            rejected.completeError(
              AgentException('O diagnóstico não permite ferramentas nativas.'),
            );
          }
        default:
          break;
      }
    });
    await Future.any<void>([
      if (limite == null) sending else sending.timeout(limite),
      rejected.future,
      if (cancelado != null)
        cancelado.then<void>(
          (_) => throw AgentException('Pedido de recuperação cancelado.'),
        ),
    ]);
    if (rejected.isCompleted) await rejected.future;
    completed = true;
  } finally {
    try {
      if (!completed) await backend.cancel();
    } finally {
      await backend.dispose();
    }
  }
  final textos = [
    for (final b in blocos)
      if (b.toString().trim().isNotEmpty) b.toString().trim(),
  ];
  if (textos.isEmpty) {
    throw AgentException('O agente não devolveu texto.');
  }
  return textos.join('\n\n');
}
