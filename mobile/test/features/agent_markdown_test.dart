import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/agent/agent_message.dart';
import 'package:mobile/features/agent/agent_timeline.dart';

Iterable<TextSpan> spans(InlineSpan span) sync* {
  if (span is TextSpan) {
    yield span;
    for (final child in span.children ?? <InlineSpan>[]) {
      yield* spans(child);
    }
  }
}

void main() {
  testWidgets(
    'streaming mantem formatacao e alinhamento quando a resposta termina',
    (tester) async {
      Widget preview(bool streaming) => MaterialApp(
        home: Scaffold(
          body: AgentTimeline(
            messageCount: streaming ? 0 : 1,
            draft: streaming ? '**Resposta**' : '',
            messageBuilder: (_, __) =>
                const AgentChatMessage(role: 'assistant', text: '**Resposta**'),
          ),
        ),
      );
      await tester.pumpWidget(preview(true));
      final streamed = tester.getTopLeft(find.byType(AgentMarkdown));
      await tester.pumpWidget(preview(false));
      expect(tester.getTopLeft(find.byType(AgentMarkdown)), streamed);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('resposta renderiza negrito e italico em vez dos marcadores', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AgentChatMessage(
            role: 'assistant',
            text:
                'Texto **negrito** e *itálico*.\n\n- Primeiro item\n- Segundo item',
          ),
        ),
      ),
    );
    final selected = tester.widgetList<SelectableText>(
      find.byType(SelectableText),
    );
    final rendered = selected
        .map((e) => e.textSpan?.toPlainText() ?? e.data ?? '')
        .join('\n');
    final all = selected
        .expand((e) => spans(e.textSpan ?? TextSpan(text: e.data)))
        .toList();
    expect(rendered, contains('negrito'));
    expect(rendered, isNot(contains('**')));
    expect(
      all.any(
        (e) =>
            e.toPlainText().contains('negrito') &&
            e.style?.fontWeight == FontWeight.w700,
      ),
      isTrue,
    );
    expect(
      all.any(
        (e) =>
            e.toPlainText().contains('itálico') &&
            e.style?.fontStyle == FontStyle.italic,
      ),
      isTrue,
    );
    expect(rendered, contains('Primeiro item'));
  });
  for (final brightness in Brightness.values) {
    testWidgets(
      'codigo e tabela largos cabem em 320px no tema ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final long = List.filled(30, 'coluna_longa').join('_');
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
              body: SingleChildScrollView(
                child: AgentChatMessage(
                  role: 'assistant',
                  text:
                      '# Título\n\n```dart\n$long\n```\n\n| Nome | Resultado |\n|---|---|\n| $long | **Concluído** |',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byWidgetPredicate(
            (e) =>
                e is SingleChildScrollView &&
                e.scrollDirection == Axis.horizontal,
          ),
          findsWidgets,
        );
      },
    );
  }
  testWidgets('texto digitado pelo usuario e preservado como no desktop', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AgentChatMessage(role: 'user', text: 'Mostre **este texto**'),
        ),
      ),
    );
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'Mostre **este texto**',
    );
  });
  testWidgets('imagem de mensagem nao inicia requisicao de rede', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AgentMarkdown(
            '![Ilustração](https://example.invalid/tracker.png)',
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.text('[Imagem: Ilustração]'), findsOneWidget);
  });
  test('links de arquivos ou comandos nao podem ser abertos pelo renderer', () {
    for (final value in [
      'file:///secret',
      'javascript:alert(1)',
      'intent://example',
      'https://user:password@example.test',
    ]) {
      expect(agentExternalLink(value), isNull);
    }
    expect(agentExternalLink('https://example.test/help')?.scheme, 'https');
  });
}
