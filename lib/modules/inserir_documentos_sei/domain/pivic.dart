/// Roteiro informado pelo usuário para proposição de PIVIC.
const pivicKey = 'inserir_documentos_sei.pivic.v1';

List<(String, String)> pivicSteps(bool postgraduate) => [
  (
    'Cadastro externo',
    'Confirme o cadastro ativo dos alunos de graduação e, quando aplicável, do orientador pós-graduando como USUÁRIO EXTERNO no SEI. A ativação pode levar até 72 horas. O plano de trabalho do aluno integra o FORMULÁRIO PIVIC.',
  ),
  (
    'Abrir processo',
    'Responsável: ${postgraduate ? 'orientador da pós-graduação' : 'orientador'}. Tipo: PROJETOS DE PESQUISA: PROPOSIÇÃO. Especificação: REGISTRO DE PIVIC. Interessados: Diretoria de Pesquisa (DIRPE) e unidade do orientador. Acesso RESTRITO; hipótese legal INFORMAÇÃO PESSOAL. SALVAR.',
  ),
  (
    'Solicitação de registro de PIVIC',
    'Incluir Documento → Solicitação de registro de PIVIC. Destinatários: unidade de lotação do orientador e Secretaria da Diretoria de Pesquisa (SECDIRPE). Acesso RESTRITO; INFORMAÇÃO PESSOAL. CONFIRMAR DADOS → Editar Conteúdo → preencher os dados. Assinaturas: ${postgraduate ? 'orientador da pós-graduação e pós-graduando' : 'orientador servidor ou professor substituto'}.',
  ),
  (
    'Formulário e assinaturas',
    'Incluir Documento → ${postgraduate ? 'Formulário PIVIC I - pós-graduando' : 'Formulário PIVIC I – servidor'}. Descrição: FORMULÁRIO PIVIC I. Acesso RESTRITO; INFORMAÇÃO PESSOAL. CONFIRMAR DADOS → Editar Conteúdo. Preencher os dados e o plano de trabalho. ${postgraduate ? 'O orientador da pós-graduação deve gerenciar liberações para assinatura externa do pós-graduando e do aluno de graduação.' : 'O orientador assina e usa GERENCIAR LIBERAÇÕES PARA ASSINATURA EXTERNA para o aluno assinar.'}',
  ),
  (
    'Anexar proposta PDF',
    'Incluir Documento → EXTERNO. Tipo: Projeto. Número / Nome na Árvore: PROPOSTA DE ATIVIDADE DE PESQUISA. Formato: NATO-DIGITAL. Informar data do documento e remetente. Acesso RESTRITO; INFORMAÇÃO PESSOAL. Selecionar o PDF da proposta e CONFIRMAR DADOS.',
  ),
  (
    'Encaminhar à diretoria',
    'Encaminhar à Diretoria da Unidade Acadêmica ou Administrativa. Registrar abaixo a data de recebimento pela diretoria para acompanhar o prazo de manifestação de até 30 dias.',
  ),
  (
    'Concordância da diretoria',
    'Em caso de aprovação da execução, a diretoria anexa o ofício de concordância e encaminha à SECDIRPE. Registrar a data de recebimento na SECDIRPE.',
  ),
  (
    'Registro e declaração',
    'A SECDIRPE recebe, registra o PIVIC, inclui a DECLARAÇÃO e devolve à unidade de origem em até 30 dias. O proponente deve acompanhar o SEI, baixar a declaração e registrar o número da pesquisa nela contido.',
  ),
];

String? validatePivic(
  Map<String, dynamic> proposal,
  List<Map<String, dynamic>> all,
) {
  for (final key in [
    'title',
    'coordinator',
    'call',
    'unit',
    'students',
    'pdf',
  ]) {
    if ('${proposal[key] ?? ''}'.trim().isEmpty) {
      return 'Preencha todos os campos obrigatórios.';
    }
  }
  final students = '${proposal['students']}'
      .split('\n')
      .where((s) => s.trim().isNotEmpty);
  if (students.length > 3) {
    return 'Cada proposta permite até 3 alunos voluntários.';
  }
  String normalized(Object? value) =>
      '$value'.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final count = all
      .where(
        (p) =>
            p['id'] != proposal['id'] &&
            normalized(p['coordinator']) ==
                normalized(proposal['coordinator']) &&
            normalized(p['call']) == normalized(proposal['call']),
      )
      .length;
  if (count >= 5) return 'O coordenador já possui 5 propostas nesta chamada.';
  if (!'${proposal['pdf']}'.toLowerCase().endsWith('.pdf')) {
    return 'Selecione a proposta em formato PDF.';
  }
  return null;
}
