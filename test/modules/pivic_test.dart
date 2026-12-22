import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/domain/pivic.dart';

void main() {
  Map<String, dynamic> proposal(int id) => {
    'id': '$id',
    'title': 'Projeto',
    'coordinator': 'Orientador',
    'call': 'Chamada 2026',
    'unit': 'FEELT',
    'students': 'Aluno',
    'pdf': 'proposta.pdf',
  };
  test('limita propostas por coordenador e chamada, permitindo editar', () {
    final all = List.generate(5, proposal);
    expect(validatePivic(proposal(6), all), contains('5 propostas'));
    expect(validatePivic(proposal(0), all), isNull);
    expect(
      validatePivic({...proposal(6), 'call': 'Outra chamada'}, all),
      isNull,
    );
    expect(
      validatePivic({...proposal(6), 'coordinator': 'Outro orientador'}, all),
      isNull,
    );
    expect(
      validatePivic({...proposal(6), 'coordinator': ' ORIENTADOR '}, all),
      isNotNull,
    );
  });
  test('limita alunos e exige PDF e dados mínimos', () {
    expect(validatePivic({...proposal(1), 'students': 'A\nB\nC'}, []), isNull);
    expect(
      validatePivic({...proposal(1), 'students': 'A\nB\nC\nD'}, []),
      isNotNull,
    );
    expect(
      validatePivic({...proposal(1), 'pdf': 'arquivo.docx'}, []),
      isNotNull,
    );
    expect(validatePivic({...proposal(1), 'students': ''}, []), isNotNull);
  });
  test('roteiro diferencia documentos e assinaturas por orientador', () {
    final server = pivicSteps(false).map((s) => s.$2).join('\n');
    final postgraduate = pivicSteps(true).map((s) => s.$2).join('\n');
    expect(server, contains('Formulário PIVIC I – servidor'));
    expect(postgraduate, contains('Formulário PIVIC I - pós-graduando'));
    expect(
      postgraduate,
      contains('orientador da pós-graduação e pós-graduando'),
    );
    expect(pivicSteps(true), hasLength(8));
    expect(server, contains('NATO-DIGITAL'));
    expect(server, contains('DECLARAÇÃO'));
  });
}
