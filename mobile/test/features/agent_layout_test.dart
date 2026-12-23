import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/agent/conversation_picker.dart';
import 'package:mobile/features/agent/agent_timeline.dart';

void main() {
  testWidgets(
    'lista de conversas cabe em 320px e permite título longo com fonte ampliada',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Scaffold(
              body: ConversationPicker(
                load: () async => [
                  {
                    'id': 'one',
                    'title': List.filled(30, 'Título longo').join(' '),
                    'provider': 'ChatGPT',
                  },
                ],
                onOpen: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nova conversa'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), 'inexistente');
      await tester.pump();
      expect(find.text('Nenhuma conversa encontrada.'), findsOneWidget);
    },
  );
  testWidgets(
    'histórico longo usa construção sob demanda e abre nas últimas mensagens',
    (tester) async {
      var built = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AgentTimeline(
              messageCount: 5000,
              messageBuilder: (_, index) {
                built++;
                return Text('Mensagem $index');
              },
            ),
          ),
        ),
      );
      expect(find.text('Mensagem 4999'), findsOneWidget);
      expect(built, lessThan(100));
      expect(tester.takeException(), isNull);
    },
  );
}
