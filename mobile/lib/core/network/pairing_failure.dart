import 'dart:convert';

/// Only known, non-sensitive server codes may reach the error UI.
String pairingFailureMessage(int status, String body) {
  String? code;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) code = decoded['code'] as String?;
  } catch (_) {}
  final reason = switch (code) {
    'pairing_invitation_invalid' =>
      'O convite está inválido, expirado ou já foi usado. Mantenha a janela do novo QR aberta até concluir Vincular.',
    'pairing_request_invalid' =>
      'O computador recebeu dados de pareamento inválidos.',
    'pairing_storage_unavailable' =>
      'O computador não conseguiu salvar o vínculo no cofre. Gerar outro QR não resolve essa falha.',
    'pairing_rate_limited' => 'Aguarde um minuto antes de tentar novamente.',
    _ =>
      status == 429
          ? 'Aguarde um minuto antes de tentar novamente.'
          : 'O computador recusou o pareamento sem informar um código de diagnóstico. Não repita o QR; informe este status ao suporte.',
  };
  return 'Pareamento: HTTP $status. $reason';
}
