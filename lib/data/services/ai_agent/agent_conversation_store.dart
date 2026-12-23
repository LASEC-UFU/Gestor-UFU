import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'agent_history.dart';

/// Single writer in the main desktop engine, shared by desktop and mobile.
class AgentConversationStore {
  AgentConversationStore({
    required this.read,
    required this.write,
    required this.listRaw,
  });
  static final instance = AgentConversationStore(
    read: (id) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return prefs.getString('${AgentHistory.keyPrefix}$id');
    },
    write: (id, value) async {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('${AgentHistory.keyPrefix}$id', value)) {
        throw StateError('Não foi possível salvar a conversa.');
      }
    },
    listRaw: () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      return [
        for (final key in prefs.getKeys())
          if (key.startsWith(AgentHistory.keyPrefix) &&
              prefs.getString(key) != null)
            prefs.getString(key)!,
      ];
    },
  );
  final Future<String?> Function(String id) read;
  final Future<void> Function(String id, String value) write;
  final Future<List<String>> Function() listRaw;
  final _turns = <String, String>{};
  final _live = <String, Map<String, dynamic>>{};
  bool isActive(String id) => _turns.containsKey(id);

  /// Ephemeral display only; never used as the revision for a durable save.
  void publish(
    AgentConversation conversation,
    String owner, {
    bool thinking = false,
  }) {
    if (_turns[conversation.id] != owner) return;
    _live[conversation.id] =
        jsonDecode(
              jsonEncode({
                ...conversation.toJson(),
                'entries': [
                  for (final entry in conversation.entries)
                    {...entry.toJson(), if (entry.running) 'running': true},
                  if (thinking)
                    {'kind': 'info', 'text': 'Pensando…', 'running': true},
                ],
              }),
            )
            as Map<String, dynamic>;
  }

  Future<AgentConversation?> view(String id) async {
    // Validate IDs even when the live map has no record.
    final saved = await load(id);
    final live = _live[id];
    return isActive(id) && live != null
        ? AgentConversation.fromJson(live)
        : saved;
  }

  Future<void> _writes = Future<void>.value();

  bool acquire(String id, String owner) {
    if (_turns.containsKey(id)) return false;
    _turns[id] = owner;
    return true;
  }

  void release(String id, String owner) {
    if (_turns[id] == owner) {
      _turns.remove(id);
      _live.remove(id);
    }
  }

  bool heldByOther(String id, String owner) =>
      _turns.containsKey(id) && _turns[id] != owner;

  Future<AgentConversation?> load(String id) async {
    if (!RegExp(r'^[A-Za-z0-9._-]{1,160}$').hasMatch(id)) {
      throw const FormatException('Identificador de conversa inválido.');
    }
    final raw = await read(id);
    if (raw == null) return null;
    final conversation = AgentConversation.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
    if (conversation.id != id)
      throw const FormatException('Conversa inconsistente.');
    return conversation;
  }

  Future<List<Map<String, Object?>>> summaries() async {
    final result = <Map<String, Object?>>[];
    for (final raw in await listRaw()) {
      try {
        final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        if (data['id'] is! String || data['title'] is! String) continue;
        result.add({
          for (final key in [
            'id',
            'title',
            'provider',
            'mode',
            'updatedAt',
            'skill',
          ])
            key: data[key],
        });
      } on Object {
        continue;
      }
    }
    result.sort((a, b) => '${b['updatedAt']}'.compareTo('${a['updatedAt']}'));
    return result;
  }

  Future<void> save(
    AgentConversation conversation, {
    String owner = 'desktop',
  }) {
    final snapshot = conversation.toSyncJson();
    final expected = conversation.revision;
    final operation = _writes.then((_) async {
      if (heldByOther(conversation.id, owner)) {
        throw StateError(
          'A conversa está sendo atualizada em outra interface.',
        );
      }
      final current = await load(conversation.id);
      if (current?.revision != expected) {
        throw StateError(
          'A conversa mudou. Reabra-a para carregar a versão atual.',
        );
      }
      await write(conversation.id, jsonEncode(snapshot));
      conversation.revision = AgentConversation.revisionOf(snapshot);
    });
    _writes = operation.catchError((Object _) {});
    return operation;
  }
}
