import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_backends.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_settings.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_text_service.dart';

class TextBackend extends AgentBackend {
  bool cancelled = false, disposed = false;
  bool hang = false;
  bool tool = false;
  final started = Completer<void>();
  @override
  String get label => 'Fixture';
  @override
  Future<String> verify() async => 'OK';
  @override
  Future<List<AgentModel>> listModels() async => [];
  @override
  void reset() {}
  @override
  Future<void> send(
    String prompt,
    List<AgentAttachment> attachments,
    AgentEventSink emit,
  ) async {
    expect(allowNativeTools, false);
    expect(tools, isEmpty);
    expect(access, AgentAccess.gestor);
    started.complete();
    if (hang) {
      await Completer<void>().future;
    }
    if (tool) {
      emit(const AgentToolEvent('fixture', 'Read', {}));
      return;
    }
    emit(const AgentTextDeltaEvent('{"candidate":'));
    emit(const AgentTextDeltaEvent('0}'));
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  test(
    'text request suppresses tools, collects streamed response and disposes backend',
    () async {
      final b = TextBackend();
      expect(await runAgentTextRequest(b, 'Fixture'), '{"candidate":0}');
      expect(b.disposed, true);
      expect(b.cancelled, false);
    },
  );
  test(
    'text request deadline cancels transport and releases backend',
    () async {
      final b = TextBackend()..hang = true;
      await expectLater(
        runAgentTextRequest(
          b,
          'Fixture',
          limite: const Duration(milliseconds: 30),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(b.cancelled, true);
      expect(b.disposed, true);
    },
  );
  test('automation cancellation terminates the provider request', () async {
    final b = TextBackend()..hang = true;
    final cancel = Completer<void>();
    final pending = runAgentTextRequest(b, 'Fixture', cancelado: cancel.future);
    final assertion = expectLater(pending, throwsA(isA<AgentException>()));
    await b.started.future;
    cancel.complete();
    await assertion;
    expect(b.cancelled, true);
    expect(b.disposed, true);
  });
  test(
    'response budget cancels the provider before accumulating excess text',
    () async {
      final b = TextBackend();
      await expectLater(
        runAgentTextRequest(b, 'Fixture', maxChars: 5),
        throwsA(isA<AgentException>()),
      );
      expect(b.cancelled, true);
      expect(b.disposed, true);
    },
  );
  test('a native tool event invalidates a text-only diagnosis', () async {
    final b = TextBackend()..tool = true;
    await expectLater(
      runAgentTextRequest(b, 'Fixture'),
      throwsA(isA<AgentException>()),
    );
    expect(b.cancelled, true);
    expect(b.disposed, true);
  });
}
