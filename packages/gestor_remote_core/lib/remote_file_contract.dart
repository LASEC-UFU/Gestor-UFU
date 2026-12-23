/// Explicit file inputs only; never a generic remote filesystem/proxy API.
const remoteUploadFields = <String, Set<String>>{
  'auditaBancas.abrirPdf': {'caminho'},
  'moodle.importarPlanilha': {'path'},
  'diario.importarPlanilha': {'path'},
  'diario.carregarJson': {'path'},
  'planosEnsino.importarWord': {'path'},
  'planosEnsino.importarBackup': {'path'},
  'planosTrabalho.importarPlanilha': {'path'},
  'planosTrabalho.preencherPlanilha': {'modelopath'},
  'planosTrabalho.salvarCadastro': {'pdfpath'},
  'planosTrabalho.inserirNoSei': {'pdfpath'},
  'ajustaHorarios.importarPlanilha': {'path'},
  'equivalencia.importarCurriculo': {'path'},
  'equivalencia.importarAnalise': {'path'},
  'progressao.anexarComprovante': {'path'},
  'progressao.lancar': {'comprovante'},
  'contas.importar': {'path'},
  'contas.importarExtrato': {'path'},
};

/// Keys keep their actual command spelling. Values are fixed safe basenames.
const remoteOutputFields = <String, Map<String, String>>{
  'auditaBancas.exportarRelatorio': {'caminho': 'relatorio.txt'},
  'relato.relatorioArvore': {'path': 'relatorio-arvore.txt'},
  'auditaBancas.exportarPdf': {'caminho': 'auditoria.pdf'},
  'moodle.exportarPlanilha': {'path': 'planejamento.xlsx'},
  'diario.salvarJson': {'path': 'diario.json'},
  'planosEnsino.exportarWord': {'path': 'plano.docx'},
  'planosEnsino.exportarBackup': {'path': 'planos.json'},
  'planosTrabalho.preencherPlanilha': {'destino': 'plano-trabalho.xlsx'},
  'ajustaHorarios.exportarGradeCsv': {'path': 'grade.csv'},
  'equivalencia.gerarCertidao': {'path': 'certidao.pdf'},
  'progressao.gerarPdf': {'path': 'progressao.pdf'},
  'contas.exportar': {'outputPath': 'contas.json'},
};

bool isRemotePathField(String key) {
  final value = key.toLowerCase();
  return value.contains('path') ||
      value.contains('file') ||
      value.contains('arquivo') ||
      value.contains('folder') ||
      value.contains('pasta') ||
      value == 'comprovante' ||
      value == 'caminho' ||
      value == 'destino';
}
