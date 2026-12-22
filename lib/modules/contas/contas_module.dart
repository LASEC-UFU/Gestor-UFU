import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gestor_ufu/platform/module/gestor_module.dart';
import 'package:gestor_ufu/platform/services/gestor_services.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'pages/contas_page.dart';
import 'application/contas_commands.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';

class ContasModule extends GestorModule {
  KeyValueStore store = KeyValueStore();
  final revision = ValueNotifier<int>(0);
  @override
  Future<void> onExternalDataChanged() async {
    revision.value++;
  }

  @override
  List<ModuleCommand> get commands => contasCommands(store);
  @override
  Future<void> activate(GestorServices services) async {
    store = services.store;
  }

  @override
  String get id => 'contas';
  @override
  String get title => 'Contas pessoais';
  @override
  String get description =>
      'Previsto e realizado, painéis expansíveis, parcelas, anotações e extratos bancários.';
  @override
  IconData get icon => Icons.account_balance_wallet_outlined;
  @override
  Color get accent => const Color(0xFF34A884);
  @override
  String get category => 'ORGANIZAÇÃO PESSOAL';
  @override
  String get route => '/contas';
  @override
  List<RouteBase> get routes => [
    GoRoute(
      path: route,
      builder: (context, state) => ValueListenableBuilder<int>(
        valueListenable: revision,
        builder: (context, value, child) =>
            ContasPage(key: ValueKey(value), store: store),
      ),
    ),
  ];
  @override
  ModuleSkill get skill => const ModuleSkill(
    title: 'Contas pessoais',
    summary: 'Pasta financeira com painéis, fórmulas e extratos.',
    body: '''
Importar Excel / JSON lê xlsx ou xlsm sem executar macros nem alterar o original.
Importa todas as abas, fórmulas, notas, cores, mesclagens, dimensões, regras
condicionais e congelamentos. BDados é migrada para o banco, sem permanecer
como aba. Configurações permite editar parâmetros e classificações automáticas.
O usuário pode editar células (duplo clique, F2 ou barra de fórmulas), copiar e
colar intervalos TSV, desfazer/refazer, buscar contas ou anotações, escolher cores
e congelamentos, criar painéis (+/−) e duplicar abas para outros anos.
Valor novo permite digitar outra quantia; Copiar mês anterior traz o valor
calculado da mesma linha e do mesmo tipo (previsto ou realizado), sem copiar
fórmulas ou anotações. Copiar e editar permite revisar a quantia antes de salvar.
Em janeiro, a cópia busca dezembro na aba do ano anterior. O balanço de janeiro
soma o resultado do mês ao saldo de dezembro do ano anterior (previsto/realizado).
Novo ano pode copiar todos os dados ou somente a estrutura. Arrastar ou usar
Shift+clique seleciona vários campos; Apagar valores e notas selecionados mantém
nomes, cores e totais de painéis. A carga privada é aplicada uma única vez.
Inserir lançamento preenche notas estruturadas e soma valores. Previsto projeta
parcelas nos meses seguintes; realizado não projeta. Parcelas que passam do ano
vão para classificação pendente, evitando escrever fora dos meses.
Importar OFX / CSV deduplica por banco, conta e FITID; pendências são classificadas
em uma conta escolhida, com opção de lembrar a descrição. CSV usa cabeçalho
data;valor;descricao e, opcionalmente, banco;tipo;id;parcela;total.
Recalcular anotação aceita linhas valor - dia/mês - descrição - parcela/total.
Anotações livres ficam preservadas e não são silenciosamente descartadas.
Exportar JSON preserva o estado completo; CSV exporta valores da aba.
Os dados pessoais ficam na chave contas.workbook.v1 do banco do Gestor.

## Colunas e estrutura da planilha
Em cada aba anual, a coluna A identifica a linha, B mostra o controle do painel
(expandir/recolher), C guarda o nome da conta ou categoria e D separa os nomes
dos valores. Cada mês ocupa três colunas consecutivas: previsto, realizado e
um separador visual. Janeiro começa em E (E previsto, F realizado, G separador);
os blocos seguintes continuam de três em três até dezembro. Anotações ficam
presas às células de valor previsto ou realizado. Cabeçalhos, cores, fórmulas,
painéis e notas também fazem parte dos dados da pasta.

## Comandos e arquivos de extrato
`contas.listar` mostra abas e lançamentos pendentes. `contas.importar` substitui
a pasta atual a partir de Excel/JSON e exige aprovação. `contas.importarExtrato`
recebe o caminho de um OFX, CSV ou PDF de extrato, preserva a pasta e acrescenta
movimentos à lista de pendências; exige aprovação. `contas.exportar` grava a
pasta completa em JSON.

Na tela, use Contas Pessoais > Importar OFX / CSV (também aceita PDF). OFX lê
data, valor, memo/nome, banco/conta, tipo e FITID. CSV requer as colunas
`data;valor;descricao` e pode acrescentar `banco;tipo;id;parcela;total`; aceita
separador vírgula também. Datas podem ser ISO ou dia/mês/ano. Valores negativos
são despesas. PDFs são lidos quando têm camada de texto e o importador considera
o primeiro valor monetário da linha como valor da movimentação; saldos e layouts
variados podem exigir revisão. PDF digitalizado como imagem não é processado
sem OCR. Nenhuma importação de extrato lança automaticamente na planilha: os
itens ficam pendentes para revisão/classificação. OFX e CSV são deduplicados;
PDF usa origem, data, valor e descrição como chave aproximada.

## Capacidades disponíveis
O usuário pode editar células por duplo clique, F2 ou barra de fórmulas; colar
intervalos TSV; desfazer/refazer; buscar contas e notas; escolher cores e
congelamentos; criar painéis (+/-); duplicar abas por ano; criar novo ano com
dados ou só estrutura; e apagar valores/notas selecionados sem remover nomes,
cores ou totais. Seleção múltipla aceita arrastar ou Shift+clique. Valor novo,
Copiar mês anterior e Copiar e editar respeitam o tipo previsto/realizado.
Lançamentos previstos projetam parcelas; realizados não. Parcelas além de
dezembro ficam pendentes. Recalcular anotação entende linhas valor, data,
descrição e parcela/total; notas livres são preservadas. A importação Excel não
executa macros e preserva fórmulas, abas, notas, cores, mesclagens, dimensões,
regras condicionais e congelamentos. BDados migra para o banco e não fica como
aba. Exportar JSON preserva o estado completo; CSV exporta valores da aba.
''',
  );
}
