import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/pairing_failure.dart';

void main() {
  test('distingue cofre indisponível de convite inválido', () {
    expect(
      pairingFailureMessage(503, '{"code":"pairing_storage_unavailable"}'),
      contains('Gerar outro QR não resolve'),
    );
    expect(
      pairingFailureMessage(403, '{"code":"pairing_invitation_invalid"}'),
      contains('janela do novo QR aberta'),
    );
  });
  test('servidor antigo e corpo não confiável não vazam conteúdo', () {
    final message = pairingFailureMessage(
      403,
      '{"error":"synthetic-sensitive-value"}',
    );
    expect(message, contains('HTTP 403'));
    expect(message, isNot(contains('synthetic-sensitive-value')));
    expect(pairingFailureMessage(502, 'not-json'), contains('HTTP 502'));
  });
  test('limite de tentativas orienta espera mesmo sem código novo', () {
    expect(pairingFailureMessage(429, '{}'), contains('um minuto'));
  });
}
