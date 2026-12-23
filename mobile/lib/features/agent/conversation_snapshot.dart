/// The fixed native bridge accepts application paths without query strings.
/// Keep both the selected conversation and its revision inside that contract.
String agentSnapshotPath(String id, String? revision) {
  if (!RegExp(r'^[A-Za-z0-9._-]{1,160}$').hasMatch(id) || id.contains('..')) {
    throw const FormatException('Conversa inválida.');
  }
  if (revision != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(revision)) {
    throw const FormatException('Revisão inválida.');
  }
  return '/api/v1/agent/conversation-view/$id/${revision ?? 'initial'}';
}
