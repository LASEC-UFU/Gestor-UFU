import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_history.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_conversation_store.dart';
import 'package:gestor_ufu/platform/remote/remote_agent_service.dart';

void main() {
  late Map<String, String> rows;
  late AgentConversationStore store;
  AgentConversation fixture() => AgentConversation(
    id: 'synthetic-conversation',
    provider: 'chatgpt',
    mode: 'cli',
    title: 'Conversa do PC',
    entries: [
      AgentEntry(AgentEntryKind.user, 'Pergunta sintética'),
      AgentEntry(AgentEntryKind.agent, 'Resposta sintética'),
    ],
    state: {'sessionId': 'synthetic-private-state'},
  );
  setUp(() {
    rows = {};
    store = AgentConversationStore(
      read: (id) async => rows[id],
      write: (id, value) async {
        rows[id] = value;
      },
      listRaw: () async => rows.values.toList(),
    );
  });
  test('resumos não transferem mensagens nem estado do provedor', () async {
    await store.save(fixture());
    final summaries = await store.summaries();
    expect(summaries.single['title'], 'Conversa do PC');
    expect(jsonEncode(summaries), isNot(contains('synthetic-private-state')));
    expect(jsonEncode(summaries), isNot(contains('Pergunta sintética')));
  });
  test(
    'impede sobrescrita por cópia desktop obsoleta após continuação móvel',
    () async {
      await store.save(fixture());
      final desktop = (await store.load('synthetic-conversation'))!;
      final mobile = (await store.load('synthetic-conversation'))!;
      mobile.entries.add(AgentEntry(AgentEntryKind.user, 'Continuação móvel'));
      await store.save(mobile, owner: 'remote');
      desktop.entries.add(AgentEntry(AgentEntryKind.user, 'Cópia antiga'));
      await expectLater(store.save(desktop), throwsStateError);
      expect(
        (await store.load(desktop.id))!.entries.last.text,
        'Continuação móvel',
      );
    },
  );
  test(
    'turno remoto bloqueia gravação desktop mesmo com revisão válida',
    () async {
      final conversation = fixture();
      await store.save(conversation);
      expect(store.acquire(conversation.id, 'remote'), isTrue);
      expect(store.acquire(conversation.id, 'desktop'), isFalse);
      await expectLater(store.save(conversation), throwsStateError);
      store.release(conversation.id, 'desktop');
      expect(store.heldByOther(conversation.id, 'desktop'), isTrue);
      store.release(conversation.id, 'remote');
      expect(store.acquire(conversation.id, 'desktop'), isTrue);
    },
  );
  test(
    'gravações concorrentes da mesma revisão não perdem mensagens',
    () async {
      await store.save(fixture());
      final a = (await store.load('synthetic-conversation'))!;
      final b = (await store.load(a.id))!;
      a.entries.add(AgentEntry(AgentEntryKind.user, 'Mensagem A'));
      b.entries.add(AgentEntry(AgentEntryKind.user, 'Mensagem B'));
      await Future.wait([
        store.save(a),
        expectLater(store.save(b), throwsStateError),
      ]);
    },
  );
  test(
    'Android abre histórico real sem expor estado nem regravar conversa',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'gestor-agent-test-',
      );
      try {
        await store.save(fixture());
        final original = rows.values.single;
        final service = RemoteAgentService(
          conversations: store,
          stateFile: File('${directory.path}/remote.json'),
        );
        final view = await service.openConversation('synthetic-conversation');
        expect((view['messages'] as List).length, 2);
        expect(jsonEncode(view), isNot(contains('synthetic-private-state')));
        expect(rows.values.single, original);
        await service.openConversation(null);
        expect(service.history, isEmpty);
        expect(rows.length, 1);
        await service.dispose();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
  test('identificador não pode apontar para caminho arbitrário', () async {
    await expectLater(store.load('../secret'), throwsFormatException);
  });
  test(
    'preview acompanha turno sem alterar revisão durável e some na liberação',
    () async {
      final conversation = fixture();
      await store.save(conversation);
      final revision = conversation.revision;
      expect(store.acquire(conversation.id, 'desktop'), true);
      conversation.entries.add(
        AgentEntry(AgentEntryKind.agent, 'Trecho ao vivo', running: true),
      );
      store.publish(conversation, 'remote');
      expect((await store.view(conversation.id))!.entries.length, 2);
      store.publish(conversation, 'desktop', thinking: true);
      final view = (await store.view(conversation.id))!;
      expect(view.entries[2].text, 'Trecho ao vivo');
      expect(view.entries[2].running, true);
      expect(view.entries.last.text, 'Pensando…');
      expect((await store.load(conversation.id))!.revision, revision);
      expect((await store.load(conversation.id))!.entries.length, 2);
      store.release(conversation.id, 'remote');
      expect(store.isActive(conversation.id), true);
      store.release(conversation.id, 'desktop');
      expect((await store.view(conversation.id))!.entries.length, 2);
    },
  );
  test(
    'snapshot por ID não muda seleção, inclui atividades e evita retransmissão',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'gestor-snapshot-test-',
      );
      try {
        final a = fixture();
        await store.save(a);
        final b = AgentConversation(
          id: 'other',
          provider: 'chatgpt',
          mode: 'cli',
          entries: [
            AgentEntry(AgentEntryKind.user, 'Outra conversa'),
            AgentEntry(AgentEntryKind.thought, '3'),
            AgentEntry(AgentEntryKind.info, 'Etapa sintética'),
          ],
        );
        await store.save(b);
        store.acquire(b.id, 'desktop');
        store.publish(b, 'desktop');
        final service = RemoteAgentService(
          conversations: store,
          stateFile: File('${directory.path}/remote.json'),
        );
        await service.openConversation(a.id);
        final snapshot = await service.snapshot(b.id);
        expect(service.conversationId, a.id);
        expect((snapshot['messages'] as List)[1]['role'], 'thought');
        expect((snapshot['messages'] as List)[2]['role'], 'info');
        expect(
          jsonEncode(snapshot),
          isNot(contains('synthetic-private-state')),
        );
        final unchanged = await service.snapshot(
          b.id,
          revision: snapshot['revision'] as String,
        );
        expect(unchanged['unchanged'], true);
        expect(unchanged.containsKey('messages'), false);
        store.acquire(b.id, 'desktop');
        expect((await service.snapshot(b.id))['busy'], true);
        store.release(b.id, 'desktop');
        await service.dispose();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
  test(
    'histórico remoto preserva cartões, entrada, resultado e erro',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'gestor-tool-test-',
      );
      try {
        final conversation = fixture();
        conversation.entries.insert(
          1,
          AgentEntry(
            AgentEntryKind.tool,
            'test-call',
            toolName: 'run_command',
            toolInput: {'command': 'ajustaHorarios.listar'},
            toolResult: 'Resultado sintético',
            toolError: true,
          ),
        );
        await store.save(conversation);
        final service = RemoteAgentService(
          conversations: store,
          stateFile: File('${directory.path}/remote.json'),
        );
        final view = await service.openConversation(conversation.id);
        final card = (view['messages'] as List)[1] as Map;
        expect(card['role'], 'tool');
        expect(card['input'], {'command': 'ajustaHorarios.listar'});
        expect(card['result'], 'Resultado sintético');
        expect(card['isError'], true);
        expect(jsonEncode(view), isNot(contains('synthetic-private-state')));
        await service.dispose();
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
  test('contexto sem estado nativo ou em outro host exige transcrição', () {
    final conversation = fixture();
    expect(conversation.effectiveAccount, 'chatgpt');
    conversation.account = 'chatgpt-extra';
    expect(conversation.effectiveAccount, 'chatgpt-extra');
    conversation.account = '';
    expect(
      conversation.canRestoreNative(
        currentMode: 'cli',
        currentAccount: 'chatgpt',
        currentMachine: 'A',
      ),
      isTrue,
    );
    conversation.state = {'machine': 'B', 'sessionId': 'synthetic'};
    expect(
      conversation.canRestoreNative(
        currentMode: 'cli',
        currentAccount: 'chatgpt',
        currentMachine: 'A',
      ),
      isFalse,
    );
    conversation.state = {};
    expect(
      conversation.canRestoreNative(
        currentMode: 'cli',
        currentAccount: 'chatgpt',
        currentMachine: 'A',
      ),
      isFalse,
    );
    expect(conversation.transcript(), contains('Pergunta sintética'));
    conversation.mode = 'apiKey';
    conversation.state = {'machine': 'A'};
    expect(
      conversation.canRestoreNative(
        currentMode: 'apiKey',
        currentAccount: 'chatgpt',
        currentMachine: 'A',
      ),
      isFalse,
    );
    conversation.state = {'messages': <Object>[]};
    expect(
      conversation.canRestoreNative(
        currentMode: 'apiKey',
        currentAccount: 'chatgpt',
        currentMachine: 'A',
      ),
      isTrue,
    );
  });
}
