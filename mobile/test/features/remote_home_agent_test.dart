import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile/main.dart';
import 'package:mobile/remote_api.dart';
import 'package:mobile/features/agent/agent_timeline.dart';
import 'package:mobile/core/network/remote_socket.dart';

class FakeSocket extends RemoteSocket {
  final controller = StreamController<dynamic>.broadcast();
  @override
  int get readyState => 1;
  @override
  void add(Object? value) {}
  @override
  Future<void> close([int? code, String? reason]) => controller.close();
  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => controller.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

class FakeAgentApi extends RemoteApi {
  FakeAgentApi()
    : super(
        host: '200::1',
        port: 443,
        token: 'synthetic',
        fingerprint: 'synthetic',
      );
  final socket = FakeSocket();
  String? opened;
  Map<String, dynamic>? snapshot;
  @override
  Future<Map<String, dynamic>> agentConversationSnapshot(
    String id, {
    String? revision,
  }) async =>
      snapshot ??
      {
        'id': id,
        'unchanged': true,
        'revision': 'synthetic-revision',
        'busy': false,
      };
  @override
  Future<void> check() async {}
  @override
  Future<List<Map<String, dynamic>>> modules() async => [];
  @override
  Future<List<Map<String, dynamic>>> tasks() async => [];
  @override
  Future<Map<String, dynamic>> agentConfiguration() async => {
    'provider': 'chatgpt',
    'conversationHistory': true,
    'conversationId': 'current',
    'conversationTitle': 'Conversa atual',
    'providers': [
      {'id': 'chatgpt', 'label': 'ChatGPT'},
    ],
  };
  @override
  Future<List<Map<String, dynamic>>> history() async => [
    {'role': 'assistant', 'text': 'Histórico atual'},
  ];
  @override
  Future<Map<String, dynamic>> agentStatus() async => {'busy': false};
  @override
  Future<List<Map<String, dynamic>>> approvals() async => [];
  @override
  Future<RemoteSocket> events() async => socket;
  @override
  Future<List<Map<String, dynamic>>> agentConversations() async => [
    {'id': 'desktop', 'title': 'Conversa feita no PC', 'provider': 'chatgpt'},
  ];
  @override
  Future<Map<String, dynamic>> openAgentConversation(String? id) async {
    opened = id;
    return {
      'id': id,
      'title': 'Conversa feita no PC',
      'provider': 'chatgpt',
      'messages': [
        {'role': 'user', 'text': 'Mensagem preservada do PC'},
      ],
    };
  }

  @override
  Future<void> close() async {
    await socket.close();
  }
}

void main() {
  testWidgets(
    'agente completo abre conversa do PC e cabe com fonte grande e teclado',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      FlutterSecureStorage.setMockInitialValues({
        'remote.speakResponses': 'false',
      });
      final api = FakeAgentApi();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: RemoteHomePage(
            themeMode: ThemeMode.light,
            onThemeModeChanged: (_) {},
            machineApi: api,
            onSwitchMachine: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Abrir menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agente'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('PowerShell'), findsNothing);
      await tester.tap(find.byTooltip('Conversas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conversa feita no PC'));
      await tester.pumpAndSettle();
      expect(api.opened, 'desktop');
      expect(
        tester.getSize(find.byType(AgentTimeline)).height,
        greaterThan(96),
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == 'Mensagem preservada do PC',
        ),
        findsOneWidget,
      );
      api.socket.controller.add(
        jsonEncode({
          'type': 'agent_tool',
          'conversationId': 'desktop',
          'id': 'tool-synthetic',
          'name': 'run_command',
          'input': {'command': 'ajustaHorarios.listar'},
        }),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('ajustaHorarios.listar'), findsOneWidget);
      expect(find.text('Executando…'), findsOneWidget);
      api.socket.controller.add(
        jsonEncode({
          'type': 'agent_tool_result',
          'conversationId': 'desktop',
          'id': 'tool-synthetic',
          'result': 'Resultado sintético',
          'isError': true,
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('Erro'), findsOneWidget);
      api.socket.controller.add(
        jsonEncode({
          'type': 'agent_tool',
          'conversationId': 'other',
          'id': 'tool-other',
          'name': 'Não deve aparecer',
          'input': {},
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('Não deve aparecer'), findsNothing);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.enterText(
        find.byType(TextField),
        'Rascunho local preservado',
      );
      api.snapshot = {
        'id': 'desktop',
        'revision': 'desktop-new-message',
        'busy': false,
        'messages': [
          {'role': 'user', 'text': 'Mensagem enviada no computador'},
        ],
      };
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText && w.data == 'Mensagem enviada no computador',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Rascunho local preservado',
      );
      api.snapshot = {
        'id': 'desktop',
        'unchanged': true,
        'revision': 'desktop-new-message',
        'busy': false,
      };
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText && w.data == 'Mensagem enviada no computador',
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
