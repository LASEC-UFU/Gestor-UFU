import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/agent/agent_tool_card.dart';
import 'package:mobile/features/agent/agent_activity.dart';

void main() {
  test('atividades usam os nomes do desktop', () {
    expect(agentActivityLabel('mcp__gestor_ufu__run_command'), 'Comando');
    expect(agentActivityLabel('Edit'), 'Editar arquivo');
    expect(agentActivityLabel('read_key'), 'Ler dados');
  });
  testWidgets('cartão IN/OUT cabe em 320px com fonte grande nos dois temas', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              children: [
                AgentToolCard(
                  key: ValueKey(brightness),
                  name: 'mcp__gestor_ufu__run_command',
                  input: {
                    'command': 'ajustaHorarios.listar',
                    'input': {'term': 'Sintético'},
                  },
                  result: List.filled(
                    100,
                    'Resultado de teste sem dados reais',
                  ).join('\n'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ajustaHorarios.listar'), findsOneWidget);
      await tester.tap(find.text('ajustaHorarios.listar'));
      await tester.pumpAndSettle();
      expect(find.text('IN'), findsOneWidget);
      expect(find.text('OUT'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('distingue execução, falha e resultado ausente', (tester) async {
    for (final state in ['running', 'error', 'missing']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AgentToolCard(
              name: 'listar',
              input: const {},
              running: state == 'running',
              isError: state == 'error',
              result: state == 'error' ? 'Falha sintética' : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(switch (state) {
          'running' => 'Executando…',
          'error' => 'Erro',
          _ => 'Resultado não registrado',
        }),
        findsOneWidget,
      );
    }
  });
}
