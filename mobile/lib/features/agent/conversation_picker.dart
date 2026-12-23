import 'package:flutter/material.dart';

class ConversationPicker extends StatefulWidget {
  const ConversationPicker({
    super.key,
    required this.load,
    required this.onOpen,
  });
  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function(String? id) onOpen;
  @override
  State<ConversationPicker> createState() => _ConversationPickerState();
}

class _ConversationPickerState extends State<ConversationPicker> {
  late Future<List<Map<String, dynamic>>> _items = widget.load();
  String _query = '';
  bool _opening = false;
  String? _error;
  Future<void> _open(String? id) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await widget.onOpen(id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Não foi possível abrir. Aguarde o agente concluir e tente novamente.',
        );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Conversas',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Atualizar conversas',
                onPressed: _opening
                    ? null
                    : () => setState(() => _items = widget.load()),
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Fechar conversas',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Buscar conversa',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (value) =>
                setState(() => _query = value.toLowerCase().trim()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.add_comment_outlined),
          title: const Text('Nova conversa'),
          onTap: _opening ? null : () => _open(null),
        ),
        if (_opening) const LinearProgressIndicator(),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _items,
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'Não foi possível listar as conversas. Confira a conexão e a versão do Gestor no computador.',
                    ),
                  ),
                );
              if (!snapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              final items = snapshot.data!
                  .where(
                    (e) => '${e['title'] ?? ''}'.toLowerCase().contains(_query),
                  )
                  .toList();
              if (items.isEmpty)
                return const Center(
                  child: Text('Nenhuma conversa encontrada.'),
                );
              return ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final title = '${item['title'] ?? ''}';
                  return ListTile(
                    title: Text(
                      title.isEmpty ? 'Conversa sem título' : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${item['provider'] ?? ''}', maxLines: 1),
                    onTap: _opening ? null : () => _open('${item['id']}'),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
