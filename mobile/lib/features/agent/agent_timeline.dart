import 'package:flutter/material.dart';

/// Lazily renders long conversations and opens at the latest message.
class AgentTimeline extends StatelessWidget {
  const AgentTimeline({
    super.key,
    required this.messageCount,
    required this.messageBuilder,
    this.draft = '',
  });
  final int messageCount;
  final Widget Function(BuildContext, int) messageBuilder;
  final String draft;
  @override
  Widget build(BuildContext context) {
    if (messageCount == 0 && draft.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Abra uma conversa em Conversas ou envie uma mensagem para começar.',
          ),
        ),
      );
    }
    final hasDraft = draft.isNotEmpty;
    return ListView.builder(
      key: const ValueKey('agent-timeline'),
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      itemCount: messageCount + (hasDraft ? 1 : 0),
      itemBuilder: (context, index) {
        if (hasDraft && index == 0)
          return Padding(
            padding: const EdgeInsets.all(12),
            child: SelectableText(draft),
          );
        return messageBuilder(
          context,
          messageCount - 1 - index + (hasDraft ? 1 : 0),
        );
      },
    );
  }
}
