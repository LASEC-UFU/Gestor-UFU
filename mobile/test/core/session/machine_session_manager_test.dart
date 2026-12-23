import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import '../../../lib/core/session/machine_session_manager.dart';

final class TestSession implements MachineSession {
  TestSession(this.context, {this.closeError = false});
  @override
  final MachineContext context;
  final bool closeError;
  bool closed = false;
  @override
  Future<void> close() async {
    closed = true;
    if (closeError) throw StateError('Falha no encerramento');
  }
}

void main() {
  late MachineSessionManager<TestSession> manager;
  final a = MachineContext(ownerRef: 'owner', machineId: 'a');
  final b = MachineContext(ownerRef: 'owner', machineId: 'b');
  Future<TestSession> connect(MachineContext target) async =>
      TestSession(target);

  setUp(() => manager = MachineSessionManager<TestSession>());

  test(
    'fecha A antes de conectar B e bloqueia envio de formulário antigo',
    () async {
      final first = await manager.select(a, connect);
      var invoked = false;
      final second = await manager.select(b, (target) async {
        expect(first.session.closed, isTrue);
        expect(manager.active, isNull);
        return TestSession(target);
      });
      await expectLater(
        manager.run(first, (_) async => invoked = true),
        throwsA(isA<StaleMachineSession>()),
      );
      expect(invoked, isFalse);
      expect(await manager.run(second, (session) async => session.context), b);
    },
  );

  test('descarta resposta atrasada de A após seleção de B', () async {
    final first = await manager.select(a, connect);
    final delayed = Completer<String>();
    final result = manager.run(first, (_) => delayed.future);
    final assertion = expectLater(result, throwsA(isA<StaleMachineSession>()));
    await manager.select(b, connect);
    delayed.complete('dados de A');
    await assertion;
  });

  test('não troca durante operação que pode alterar dados', () async {
    final first = await manager.select(a, connect);
    final delayed = Completer<void>();
    final result = manager.run(first, (_) => delayed.future, mutates: true);
    await expectLater(manager.select(b, connect), throwsStateError);
    expect(manager.active, same(first));
    delayed.complete();
    await result;
    expect((await manager.select(b, connect)).context, b);
  });

  test(
    'logout durante conexão fecha sessão tardia e não restaura acesso',
    () async {
      final delayed = Completer<TestSession>();
      final selection = manager.select(a, (_) => delayed.future);
      final assertion = expectLater(
        selection,
        throwsA(isA<StaleMachineSession>()),
      );
      await Future<void>.delayed(Duration.zero);
      await manager.disconnect();
      final lateSession = TestSession(a);
      delayed.complete(lateSession);
      await assertion;
      expect(lateSession.closed, isTrue);
      expect(manager.active, isNull);
    },
  );

  test('sessão de outra conta ou máquina é rejeitada', () async {
    final wrong = TestSession(
      MachineContext(ownerRef: 'other', machineId: 'a'),
    );
    await expectLater(
      manager.select(a, (_) async => wrong),
      throwsA(isA<StaleMachineSession>()),
    );
    expect(wrong.closed, isTrue);
    expect(manager.active, isNull);
  });

  test('falha de B não redireciona operações para A', () async {
    final first = await manager.select(a, connect);
    await expectLater(
      manager.select(b, (_) async => throw StateError('offline')),
      throwsStateError,
    );
    expect(manager.active, isNull);
    expect(first.session.closed, isTrue);
    await expectLater(
      manager.run(first, (_) async => true),
      throwsA(isA<StaleMachineSession>()),
    );
    expect((await manager.select(a, connect)).context, a);
  });

  test('trocas concorrentes não criam destinos ambíguos', () async {
    final delayed = Completer<TestSession>();
    final first = manager.select(a, (_) => delayed.future);
    await expectLater(manager.select(b, connect), throwsStateError);
    delayed.complete(TestSession(a));
    expect((await first).context, a);
  });

  test('falha ao fechar impede conexão ao novo destino', () async {
    await manager.select(a, (_) async => TestSession(a, closeError: true));
    var invoked = false;
    await expectLater(
      manager.select(b, (target) async {
        invoked = true;
        return TestSession(target);
      }),
      throwsStateError,
    );
    expect(invoked, isFalse);
    expect(manager.active, isNull);
    await expectLater(manager.select(b, connect), throwsStateError);
    expect(manager.active, isNull);
  });

  test('retornar à mesma máquina não revalida uma lease antiga', () async {
    final first = await manager.select(a, connect);
    await manager.select(b, connect);
    final next = await manager.select(a, connect);
    expect(next, isNot(same(first)));
    await expectLater(
      manager.run(first, (_) async => true),
      throwsA(isA<StaleMachineSession>()),
    );
  });

  test('erro de mutação libera bloqueio sem repetir a operação', () async {
    final first = await manager.select(a, connect);
    var attempts = 0;
    await expectLater(
      manager.run(first, (_) async {
        attempts++;
        throw StateError('Falha');
      }, mutates: true),
      throwsStateError,
    );
    expect(attempts, 1);
    expect((await manager.select(b, connect)).context, b);
  });

  test('mesmo machineId em outra conta encerra sessão anterior', () async {
    final first = await manager.select(a, connect);
    final other = MachineContext(ownerRef: 'other', machineId: a.machineId);
    final second = await manager.select(other, connect);
    expect(first.session.closed, isTrue);
    expect(second.context, other);
    await expectLater(
      manager.run(first, (_) async => true),
      throwsA(isA<StaleMachineSession>()),
    );
  });
}
