import 'dart:convert';
import 'package:flutter/material.dart';
import 'agent_message.dart';
import 'agent_activity.dart';

/// Read-only command evidence. Expanding never executes the command again.
class AgentToolCard extends StatelessWidget {
  const AgentToolCard({
    super.key,
    required this.name,
    required this.input,
    this.result,
    this.running = false,
    this.isError = false,
  });
  final String name;
  final Map<String, dynamic> input;
  final String? result;
  final bool running;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = AgentChatColors(context);
    final label = agentActivityLabel(name);
    final command = input['command']?.toString();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Material(
        color: colors.card,
        borderRadius: BorderRadius.circular(6),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          title: Text(
            label,
            style: TextStyle(
              color: colors.text,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (command != null)
                Text(
                  command,
                  style: TextStyle(
                    color: colors.text,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
              Text(
                running
                    ? 'Executando…'
                    : isError
                    ? 'Erro'
                    : result == null
                    ? 'Resultado não registrado'
                    : 'Concluído · toque para ver',
                style: TextStyle(color: isError ? colors.error : colors.muted),
              ),
            ],
          ),
          children: [
            _section(
              'IN',
              const JsonEncoder.withIndent('  ').convert(input),
              colors,
            ),
            const SizedBox(height: 8),
            _section(
              isError ? 'ERRO' : 'OUT',
              running ? 'Executando…' : result ?? 'Resultado não registrado',
              colors,
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String label, String value, AgentChatColors colors) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: label == 'ERRO' ? colors.error : colors.muted,
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: SingleChildScrollView(
          child: SelectableText(
            value,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: colors.text,
            ),
          ),
        ),
      ),
    ],
  );
}
