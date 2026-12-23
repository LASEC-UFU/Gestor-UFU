import 'package:test/test.dart';
import 'package:gestor_remote_core/remote_file_contract.dart';

void main() {
  test('contrato reconhece entradas reais e nega campos não autorizados',(){
    expect(remoteUploadFields['auditaBancas.abrirPdf'],contains('caminho'));
    expect(remoteUploadFields['contas.importarExtrato'],contains('path'));
    expect(remoteUploadFields['planosTrabalho.preencherPlanilha'],contains('modelopath'));
    expect(remoteUploadFields.containsKey('shell'),isFalse);
    expect(remoteUploadFields['contas.importarExtrato'],isNot(contains('arbitrary')));
  });
  test('saídas usam somente nomes fixos sem caminhos controlados pelo cliente',(){
    for(final fields in remoteOutputFields.values) {
      for(final name in fields.values) {
        expect(name, matches(RegExp(r'^[a-z0-9.-]+$')));
        expect(name, isNot(contains('..')));
      }
    }
    expect(remoteOutputFields['planosTrabalho.preencherPlanilha']!['destino'],'plano-trabalho.xlsx');
  });
  test('campos de caminho em português e inglês são restritos',(){
    for(final key in ['caminho','destino','outputPath','pdfPath','comprovante','pasta']) {
      expect(isRemotePathField(key),isTrue);
    }
    expect(isRemotePathField('displayName'),isFalse);
  });
}
