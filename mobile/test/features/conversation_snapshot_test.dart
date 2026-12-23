import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/agent/conversation_snapshot.dart';

void main() {
  test('snapshot usa caminho compatível com bridge fixa, sem query string', () {
    final revision = List.filled(64, 'a').join();
    expect(
      agentSnapshotPath('pc-conversation', null),
      '/api/v1/agent/conversation-view/pc-conversation/initial',
    );
    final path = agentSnapshotPath('pc-conversation', revision);
    expect(Uri(path: path).path, path);
    expect(path, endsWith('/$revision'));
    expect(path.contains(RegExp(r'[?#\\]')), false);
  });
  test('recusa redirecionamento de destino, traversal e revisão livre', () {
    for (final id in ['../other', 'a..b', 'https://other', 'a?x=1', 'a/b']) {
      expect(() => agentSnapshotPath(id, null), throwsFormatException);
    }
    expect(
      () => agentSnapshotPath('safe', 'revision?x=1'),
      throwsFormatException,
    );
  });
}
