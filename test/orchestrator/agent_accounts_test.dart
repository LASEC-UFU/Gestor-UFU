import 'package:flutter_test/flutter_test.dart';

import 'package:gestor_ufu/data/services/ai_agent/agent_settings.dart';
import 'package:gestor_ufu/orchestrator/application/ai_memory.dart';
import 'package:gestor_ufu/orchestrator/application/orq_settings.dart';

void main() {
  group('AgentAccount', () {
    test('conta padrão usa a pasta normal do CLI', () {
      final claude = AgentAccount.standard(AgentProvider.claude);
      expect(claude.isDefault, isTrue);
      expect(claude.directory, isNull);
      expect(claude.environment, isEmpty);
    });

    test('conta extra isola a pasta de cada CLI', () {
      const claude = AgentAccount(
        id: 'claude-trabalho',
        provider: AgentProvider.claude,
        name: 'Trabalho',
      );
      const codex = AgentAccount(
        id: 'chatgpt-pessoal',
        provider: AgentProvider.chatgpt,
        name: 'Pessoal',
      );
      expect(claude.isDefault, isFalse);
      expect(claude.environment.keys, ['CLAUDE_CONFIG_DIR']);
      expect(
        claude.environment['CLAUDE_CONFIG_DIR'],
        AgentAccount.directoryFor('claude-trabalho'),
      );
      expect(codex.environment.keys, ['CODEX_HOME']);
      expect(
        AgentAccount.directoryFor('claude-trabalho'),
        isNot(AgentAccount.directoryFor('chatgpt-pessoal')),
      );
    });

    test('só Claude Code e Codex aceitam contas extras', () {
      expect(AgentAccount.supportsExtra(AgentProvider.claude), isTrue);
      expect(AgentAccount.supportsExtra(AgentProvider.chatgpt), isTrue);
      expect(AgentAccount.supportsExtra(AgentProvider.gemini), isFalse);
      expect(AgentAccount.supportsExtra(AgentProvider.copilot), isFalse);
    });

    test('newId gera ids únicos e nunca o da conta padrão', () {
      final taken = {'claude-trabalho'};
      expect(
        AgentAccount.newId(AgentProvider.claude, 'Trabalho', taken.contains),
        'claude-trabalho-2',
      );
      expect(
        AgentAccount.newId(AgentProvider.chatgpt, '  Conta #2 ', (_) => false),
        'chatgpt-conta-2',
      );
      expect(
        AgentAccount.newId(AgentProvider.claude, '***', (_) => false),
        'claude-conta',
      );
    });
  });

  group('AgentSettings por conta', () {
    test('modelo da conta extra herda o da conta padrão', () {
      final settings = AgentSettings();
      settings.setModel(AgentProvider.claude, AgentAuthMode.cli, 'opus');
      expect(
        settings.modelOf(
          'claude-trabalho',
          AgentProvider.claude,
          AgentAuthMode.cli,
        ),
        'opus',
      );
      settings.setModelOf('claude-trabalho', AgentAuthMode.cli, 'sonnet');
      expect(
        settings.modelOf(
          'claude-trabalho',
          AgentProvider.claude,
          AgentAuthMode.cli,
        ),
        'sonnet',
      );
      expect(
        settings.modelFor(AgentProvider.claude, AgentAuthMode.cli),
        'opus',
      );
    });

    test('selecionar conta troca provedor e conta', () {
      final settings = AgentSettings();
      const codex = AgentAccount(
        id: 'chatgpt-pessoal',
        provider: AgentProvider.chatgpt,
        name: 'Pessoal',
      );
      settings.select(codex);
      expect(settings.provider, AgentProvider.chatgpt);
      expect(settings.account, 'chatgpt-pessoal');
    });
  });

  group('OrqSettings.accounts', () {
    final settings = OrqSettings(
      profiles: const [
        OrqProfile(id: 'claude-trabalho', provider: 'claude', name: 'Trabalho'),
        OrqProfile(id: 'chatgpt-pessoal', provider: 'chatgpt', name: 'Pessoal'),
        OrqProfile(id: 'claude-lab', provider: 'claude', name: 'Lab'),
      ],
    );

    test('lista a padrão de cada provedor seguida das extras', () {
      expect(settings.accounts.map((a) => a.id), [
        'claude',
        'claude-trabalho',
        'claude-lab',
        'chatgpt',
        'chatgpt-pessoal',
        'gemini',
        'copilot',
      ]);
    });

    test('coordenador numa conta extra e volta à padrão se ela sumir', () {
      settings.coordinatorAccount = settings.account('chatgpt-pessoal')!;
      expect(settings.coordinator, AgentProvider.chatgpt);
      expect(settings.coordinatorProfile, 'chatgpt-pessoal');
      expect(settings.coordinatorAccount.id, 'chatgpt-pessoal');

      final removed = OrqSettings(
        coordinator: AgentProvider.chatgpt,
        coordinatorProfile: 'chatgpt-pessoal',
      );
      expect(removed.coordinatorAccount.id, 'chatgpt');
    });
  });

  group('AiMemoryBridge', () {
    test('ftsQuery monta termos FTS5 seguros', () {
      expect(
        AiMemoryBridge.ftsQuery('Como gerar o relatório "SEI"? para a UFU'),
        '"gerar" OR "relatório" OR "sei" OR "ufu"',
      );
      expect(AiMemoryBridge.ftsQuery('a o e'), isEmpty);
      expect(
        AiMemoryBridge.ftsQuery('um dois tres quatro cinco', maxTerms: 2),
        '"dois" OR "tres"',
      );
    });

    test('páginas das conversas compartilhadas', () {
      expect(
        AiMemoryBridge.conversationPage('abc'),
        'agentes/conversas/abc.md',
      );
      expect(
        AiMemoryBridge.coordinatorChatPage('x1'),
        'orquestrador/conversas/x1.md',
      );
      expect(
        AiMemoryBridge.toolNames,
        containsAll(['memory_search', 'memory_read', 'memory_save']),
      );
    });
  });
}
