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
Clique simples seleciona a célula; duplo clique ou F2 abre o editor unificado
de valor/fórmula e anotações abaixo dela. A barra superior permite editar
células com no máximo uma linha de anotação; Enter/Tab salva e Esc cancela.
É possível copiar intervalos, colar valores nos campos, desfazer/refazer, buscar
contas ou anotações, escolher cores
e congelamentos, criar painéis (+/−) e duplicar abas para outros anos.
Valor novo abre um campo no mesmo editor; Copiar mês anterior prepara o valor
calculado da mesma linha e do mesmo tipo (previsto ou realizado), sem copiar
fórmulas ou anotações, para revisar e Salvar. Nada é gravado ao apenas copiar.
Em janeiro, a cópia busca dezembro na aba do ano anterior. O balanço de janeiro
soma o resultado do mês ao saldo de dezembro do ano anterior (previsto/realizado).
Novo ano pode copiar todos os dados ou somente a estrutura. Arrastar ou usar
Shift+clique seleciona vários campos; Apagar valores e notas selecionados mantém
nomes, cores e totais de painéis. A carga privada é aplicada uma única vez.
Inserir lançamento abre outra linha no editor. Recalcular anotação e parcelas
projeta lançamentos previstos; realizado não deve projetar. Parcelas fora do ano
vão para classificação pendente, evitando escrever fora dos meses.
Importar OFX / CSV deduplica por banco, conta e FITID; pendências são classificadas
em uma conta escolhida, com opção de lembrar a descrição. CSV usa cabeçalho
data;valor;descricao e, opcionalmente, banco;tipo;id;parcela;total.
Recalcular anotação aceita linhas valor - dia/mês - descrição - parcela/total.
Anotações livres ficam preservadas e não são silenciosamente descartadas.
Exportar JSON preserva o estado completo; CSV exporta valores da aba.
Os dados pessoais ficam na chave contas.workbook.v1 do banco do Gestor.

## Interface financeira por cards
A tela é um painel financeiro, sem letras de colunas, números de linhas ou barra
lateral permanente. Meses ficam lado a lado, com rolagem horizontal; contas e
categorias ficam na vertical. No Windows, deslize a barra horizontal para mudar
de mês. A busca aceita Enter e fica na mesma faixa dos comandos. As abas anuais
ficam no rodapé.
Novo card cria uma categoria Única ou Previsto/Realizado. Cada categoria visual
tem sua cor: Saldos, Receitas, Despesas, Reservas ou Categoria. Cabeçalhos dos
meses alternam índigo e azul-petróleo; a coluna de contas e categorias tem
destaque próprio. Valores negativos aparecem em vermelho, positivos em verde
e zero em cor neutra, inclusive em fórmulas, totais e na soma da seleção.
O menu ⋯ no nome do card permite renomear, escolher Categoria visual, converter
o tipo, inserir conta e excluir o card com confirmação. A categoria visual é
independente dos cálculos e da organização Único/Previsto/Realizado.
Em Tipo do card…, Colunas por mês permite exibir apenas Previsto, apenas
Realizado ou as duas colunas, independentemente da organização das linhas.
A outra coluna continua disponível nas fórmulas e volta a aparecer ao escolher
Duas colunas — mostrar Previsto e Realizado. Essa opção desfaz as mesclagens
horizontais de pares do mesmo mês nas linhas do card. Mesclagens que abrangem
mais de um mês ou mais de uma linha continuam a ser respeitadas.
Importar extrato fica no topo; Mais opções reúne arquivo, edição, organização,
classificação e visualização. Editar e formatar abre a barra de valor/fórmula,
cores, alinhamento e mesclagem; ela não fica permanentemente na tela.
Para selecionar a linha inteira use a pequena alça ⋮ à esquerda da conta;
arrastar/Shift seleciona várias. Para selecionar colunas, use os cabeçalhos
Previsto/Realizado dos meses (Shift/arraste/Ctrl), em vez de letras de Excel.
Arraste a borda desses cabeçalhos para largura e a borda inferior da alça para
altura. Duplo clique/F2 continua abrindo a edição inline de valor e anotações.
Na área de card duplo, as duas posições mensais continuam livres para texto,
valor e fórmula, e a identificação no card indica a área aberta. O cabeçalho
principal mantém seus totais Previsto e Realizado; clicar neles troca a área.
Nenhum valor/fórmula/anotação é migrado pelo novo visual. Os endereços abaixo
continuam sendo o formato interno para comandos e banco, não rótulos visíveis.

## Consultar pelo Android
Com o Gestor UFU atualizado no celular e no computador pareado, abra
Módulos → Contas pessoais. O painel usa a pasta do computador conectado.
Deslize entre meses ou use o seletor no topo. Escolha o ano no rodapé, toque em +/− para abrir ou
recolher cards e toque nos totais do card duplo para trocar de área.
Para ler uma anotação, toque na célula. Atualizar contas busca a pasta
novamente. Ações do módulo reúne os comandos remotos disponíveis.
Abrir cards, navegar e consultar anotações nessa tela não grava na pasta.

## Colunas e estrutura interna da pasta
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

Na tela, use Contas Pessoais > Importar extrato (também aceita PDF). OFX lê
data, valor, memo/nome, banco/conta, tipo e FITID. CSV requer as colunas
`data;valor;descricao` e pode acrescentar `banco;tipo;id;parcela;total`; aceita
separador vírgula também. Datas podem ser ISO ou dia/mês/ano. Valores negativos
são despesas. PDFs são lidos quando têm camada de texto e o importador considera
o primeiro valor monetário da linha como valor da movimentação; saldos e layouts
variados podem exigir revisão. PDF digitalizado como imagem não é processado
sem OCR. Nenhuma importação de extrato lança automaticamente na planilha: os
itens ficam pendentes para revisão/classificação. OFX e CSV são deduplicados;
PDF usa origem, data, valor e descrição como chave aproximada.

## Documentos bancários e holerites: preencher o Realizado com anotações
Quando o usuário pedir o preenchimento a partir de documentos, registrar os
detalhes como anotações/comentários das células de REALIZADO, no ano e mês
do documento. Não colocar pagamentos já feitos no Previsto nem projetar
parcelas futuras no Realizado. Apenas receber um arquivo não autoriza gravar:
apresente a classificação para revisão e respeite as confirmações exigidas.
Use a autorização já dada na conversa para pedidos de preenchimento; não
peça outra permissão genérica se o destino e a competência já estiverem claros.
Pergunte somente sobre ambiguidades reais ou confirmações exigidas pelo comando.

Destino conforme o documento e as contas que realmente existem na pasta:
- Fatura/compras de cartão de crédito: Despesas Crédito (ou Despesas Credito).
- Gastos pagos por débito em conta, cartão de débito, PIX ou boleto: Despesas
  Débito (ou Despesas Debito), quando o documento comprovar que são despesas.
- Holerite: proventos/rubricas de rendimento em Rendimentos UFU; descontos
  em Descontos UFU. Manter cada rubrica em uma linha de anotação, com seu
  nome/código, valor e parcela atual/total quando essas informações existirem.

ATENÇÃO: CREDIT/DEBIT no OFX indica entrada/saída, não o tipo de cartão.
Crédito recebido no banco não é automaticamente Despesas Crédito. Depósitos,
transferências e estornos não devem ser classificados como despesa sem análise.
Não somar compras da fatura e o pagamento dessa mesma fatura duas vezes.
Não lançar o salário líquido depositado novamente quando proventos e descontos
do holerite já contabilizam a remuneração; use-o para conciliação. Se o meio de
pagamento, a competência ou a conta de destino forem ambíguos, pergunte.
Não confundir competência do holerite com mês de depósito: quando divergirem,
seguir o critério já autorizado para a pasta ou esclarecer antes de gravar.

Leia contas.workbook.v1 antes de gravar. Localize a aba anual e as linhas pelas
colunas C (nomes das contas) e B (painéis); não use números de linha fixos.
Em cards Únicos/linhas legadas, Realizado usa coluna 6+3*(mês-1): janeiro F, fevereiro I, março L, abril O,
maio R, junho U, julho X, agosto AA, setembro AD, outubro AG, novembro AJ,
dezembro AM. Não escrever o Realizado na coluna Previsto adjacente nesses cards.
Em cards duplos, o destino é a área actual (Realizado), e as duas colunas mensais
da área podem conter texto ou valor. Respeite o layout existente e as mesclagens;
em uma linha nova vazia, prefira descrição à esquerda e quantia à direita.
O comentário fica em sheets[índice].cells[referência].note, como texto.
Itens reconhecidos pelo editor seguem uma linha por movimentação/rubrica:
valor - dia/mês - descrição - parcela/total (ex.: -120.00 - 15/03 - Compra - 03/10).
Sem parcelamento, usar 01/01; não inventar parcelas ausentes no documento.
Preservar datas/metadados existentes. Em holerite sem dia, 01/MM pode servir
somente como marcador técnico da competência, nunca como data de pagamento
supostamente extraída. A interface não exige informar uma data ao editar.

Use contas.importarExtrato para OFX/CSV/PDF de extrato: movimentos entram
pendentes, sem lançamento automático. contas.importar substitui a pasta e não
serve para acrescentar extrato ou holerite. Consulte list_commands e prefira
os comandos disponíveis. Se não houver comando específico para comentários,
use read_key e patch_json nos campos necessários, preservando o restante.
Não invente um comando de importação de holerite. PDF sem texto requer OCR;
use read_document em fatias ou read_spreadsheet no intervalo necessário.

Despesas/descontos normalmente negativos; rendimentos positivos, respeitando
a convenção da pasta e os sinais comprovados. Concilie os totais do documento,
preserve notas livres e deduplique por origem/FITID/competência/rubrica; não
substitua anotações anteriores por uma nova importação sem revisão. Se houver
valor manual sem detalhamento, não o some de novo às mesmas movimentações.
Anotar uma célula com fórmula não autoriza substituir sua fórmula: preserve f.
Atualize v somente em células sem fórmula, quando o lançamento estiver
autorizado e os detalhes forem conciliados; totais calculados permanecem fórmulas.
Ao terminar, informe documento/competência, contas e células de Realizado
alteradas, quantidade de itens, totais e pendências, sem expor dados sensíveis.

## Reorganizar linhas e cards
Há cards Únicos e cards Previsto/Realizado. Botão direito no cabeçalho > Tipo do
card… converte entre eles; Novo painel também permite escolher o tipo. Converter
para duplo mantém as linhas existentes no Previsto e cria uma linha vazia para o
Realizado. Se já havia dados realizados, as contas existentes aparecem nas duas
visões exclusivas, com nomes compartilhados e valores independentes por coluna.
Converter para Único reúne as linhas das duas áreas sem apagá-las.
No duplo, clicar na seta para a direita expande diretamente no Previsto.
Mesmo após fechar no Realizado, reabrir volta ao Previsto. A seta para baixo
recolhe. O nome da área
fica no cabeçalho. Botão direito > Abrir Previsto / Abrir Realizado troca a área.
Expandir todos abre os cards no Previsto e nunca mostra as duas áreas do mesmo card.
Previsto tem destaque azul; Realizado, turquesa. As duas colunas mensais da área
aberta aceitam texto, valores e fórmulas: é possível colocar descrição à esquerda
e quantia à direita ou mesclar ambas. No cabeçalho do card expandido, o total da
área ativa ganha cor mais forte e uma faixa inferior; clicar no total da outra
área troca diretamente a lista.
O clipboard de células é preservado na troca. Subtotais comuns somam as duas
colunas das linhas da área, ignorando textos; linhas compartilhadas legadas
(both) conservam os cálculos por coluna para não duplicar valores antigos.
Cálculos personalizados existentes no Previsto
são preservados, exigindo conferência ao reorganizar as linhas que utilizam.
Salvar/Não salvar/Cancelar protege rascunhos ao trocar área ou tipo. Desfazer
restaura a conversão. Importar/exportar JSON preserva tipos, áreas e estado.
No banco, cells[B<cabeçalho>].cardModel identifica o card duplo por id e view
(planned/actual). rows[linha].cardAreas[id] identifica a área de cada linha;
both identifica uma conta já preenchida nas duas colunas antes da conversão.
Para documentos bancários/holerites, não preencher as colunas Realizado de linhas
marcadas planned: localize/crie a conta na área actual do card. Se ainda há só a
linha vazia, prepare as contas nessa área pela interface antes de classificar.
O simples nome de uma conta dentro do Previsto não a torna destino do Realizado.
Não inventar comandos de conversão nem mover dados entre áreas por coincidência
de nome. Os números de linha mudam; localize os registros pelo nome e pela área.

O menu da linha ou do card oferece Mover para cima e Mover para baixo quando
existe um vizinho visível no mesmo nível. Um card leva suas contas, inclusive
quando expandido. A operação preserva as áreas e pode ser desfeita.
Clique na alça ⋮ à esquerda para selecionar a linha inteira com bordas azuis;
arrastar pelas alças ou Shift+clique seleciona várias linhas. Se o card estiver
recolhido, selecionar seu número inclui também todas as linhas internas.
Botão direito na alça > Recortar linha/card ou Copiar linha/card. No destino,
Colar linha/card... oferece Substituir destino ou Inserir e deslocar para baixo.
Ctrl+X/C/V também funciona na grade. Recortar só remove a origem após colar.
Substituir remove a linha de destino ou seu card inteiro se estiver recolhido;
o tamanho do trecho é ajustado, sem sobrepor silenciosamente os cards seguintes.
Recolha o card para transferi-lo inteiro; seleção parcial que corta um card ou
mesclagem é recusada. Se houver edição pendente, resolva Salvar/Não salvar/Cancelar.
O clipboard de linhas funciona na mesma aba e é invalidado se os dados mudarem.
Desfazer restaura os dados e a posição anterior. Os números mudam após os movimentos:
localize novamente o destino pelo nome, sem reutilizar números antigos cegamente.

Cards podem ficar dentro de outros cards, mantendo expansão própria e a do pai.
Valores, notas, estilos, regras e referências de fórmulas acompanham a transferência;
cópias respeitam referências relativas e absolutas. Subtotais simples somam somente
filhos diretos. No Balanço do Mês com soma simples na mesma coluna, um card filho
não é contado de novo se seu pai já está na soma. Fórmulas personalizadas fora desse
perfil são preservadas, exigindo conferência antes de assumir totais equivalentes.
ROWSET é um agrupamento interno gerado para referências que ficam descontínuas;
não é uma função de Excel para recomendar ao usuário. Não usar JavaScript nas células.
Aplicar somente à aba autorizada; não reorganizar outros anos por consequência.

## Alinhamento e exclusão de linha
Em Editar e formatar, clique na seta junto ao balde (Cor de preenchimento) ou ao A (Cor da
fonte). Uma paleta abre na própria tela; escolher uma cor aplica à seleção.
Também aceita #RRGGBB. Os controles não dependem de janelas nativas do WebView.
O cabeçalho do card usa a paleta fixa da Categoria visual, escolhida no menu ⋯;
cores antigas/importadas continuam nos dados, sem dominar a apresentação nova.
A área ativa mantém uma faixa inferior. Cores manuais nos itens podem ser
aplicadas pela barra de edição. Para colunas inteiras, clique nos cabeçalhos
Previsto/Realizado; arraste ou Shift+clique para um intervalo,
Ctrl+clique para colunas não vizinhas. A formatação alcança as linhas ocultas da
seleção também, sem alterar seus valores/fórmulas/anotações. Mesclagens tocadas
pela seleção recebem a formatação inteira. Desfazer restaura os estilos.
Arraste a borda direita do cabeçalho para aumentar/diminuir a largura;
arraste a borda inferior da alça ⋮ para mudar a altura. Se várias colunas
estão selecionadas, redimensionar uma aplica a mesma largura às selecionadas.
Dimensões são persistidas e preservam os metadados das áreas.

Selecione uma célula, um intervalo (Shift+clique/arraste) ou a linha inteira pelo
alça ⋮. Em Editar e formatar, use Alinhar à esquerda, Centralizar ou Alinhar à direita.
Os botões indicam o alinhamento comum da seleção; em seleção mista nenhum fica
pressionado. A formatação preserva valor, fórmula, anotações, cores e rascunhos,
é salva na pasta e pode ser desfeita/refeita.
No botão direito da linha, Apagar esta linha remove a linha física e desloca as
seguintes para cima, inclusive quando for a última conta do card. O card permanece
vazio e a linha não é recriada ao reabrir. Para adicionar outra, clique com o botão
direito no cabeçalho do card > Inserir linha abaixo. Desfazer restaura a linha;
Excluir card inteiro continua sendo a ação separada para remover todo o card.

## Interface de anotações
Duplo clique abre o editor abaixo da célula, sem diálogo de valor separado.
Clique simples e setas apenas selecionam. Cada campo Valor aceita quantia ou =fórmula.
Com no máximo uma linha de anotação, também é possível editar pela barra superior:
Enter/Tab confirma; Esc cancela. Alterar o valor/fórmula de um item único preserva
descrição, parcelas e metadados. Na troca de célula, um rascunho da barra também
usa Salvar/Não salvar/Cancelar. Com múltiplas linhas ou editor aberto, a barra
fica somente para consulta, evitando duas edições concorrentes da mesma célula.
Salvar reúne valor/fórmula e notas; editar os valores dos itens calcula a soma.
Fórmula manual ou valor divergente de notas antigas aparece em campo explícito:
alterar um valor de item limpa esse cálculo e passa a usar os itens. Descrição,
parcela ou observação sozinhas preservam o cálculo existente. Fórmulas usam o
motor restrito da planilha (SUM, SUMIF, ABS, ROUND, MIN, MAX, referências e
aritmética); expressão inválida/circular impede salvar sem mudar os dados.
Na aba atual, use =serviços.janeiro.previsto ou =serviços.janeiro.realizado.
Troque espaços por sublinhados, como em internet_residencial.janeiro.realizado.
Para nomes repetidos, inclua o card, como em despesas.mensalidade.janeiro.previsto.
O campo de referência ao lado da fórmula mostra o nome que pode ser copiado.
As referências por nome ficam vinculadas à célula quando a fórmula é salva,
e fórmulas com endereços do Excel continuam funcionando.
Não use JavaScript nem prometa suportar toda função de Excel.
O cabeçalho
Valor/Descrição/Parcela/Total aparece uma única vez. Passar o mouse no indicador
vermelho mostra a nota, com endereço centralizado na primeira linha, somente
quando existem duas ou mais linhas. A prévia mostra valor calculado e descrição,
com parcela/total apenas quando parcelado; fórmulas extensas ficam preservadas
nos dados e no editor, sem aparecer na prévia. Textos livres são mantidos.
Um item único não mostra indicador nem
prévia rápida; seus detalhes continuam disponíveis pelo duplo clique.
Selecionar outra célula fecha o editor anterior; o novo só abre com duplo clique,
F2 ou ação explícita de edição. Esc e Fechar têm a mesma ação. Se houver rascunho,
Salvar/Não salvar/Cancelar controla a troca ou fechamento. Setas dentro de um
campo editam seu texto; setas com foco na grade trocam a célula. Ctrl+Enter salva.
Arrastar ou Shift+clique seleciona um intervalo. A soma dos valores e fórmulas
visíveis aparece no canto direito da linha das abas anuais. Texto, células vazias
e erros não entram na soma. Ctrl+C copia células; Ctrl+X prepara recorte e só
apaga a origem após uma colagem válida; Ctrl+V cola na primeira célula do destino.
Valores, fórmulas, anotações, estilos e mesclagens completas acompanham o trecho;
cópias ajustam referências relativas e preservam as absolutas. Funciona entre
áreas e abas da mesma pasta. Texto tabulado do Excel também pode ser colado.
Cabeçalhos e controles dos cards são protegidos. Até 20.000 células por operação;
uma mesclagem parcial é recusada. Desfazer restaura origem e destino. Esc cancela
o recorte/cópia pendente. Dentro de um campo de texto os atalhos editam só o campo.
Na barra superior, Mesclar células reúne a seleção; se outras células tiverem
conteúdo/anotações, pede confirmação para manter só a primeira. Desmesclar células
separa o intervalo selecionado. A confirmação não é necessária para células vazias.

## Outras capacidades disponíveis
O usuário edita pelo painel inline, com duplo clique/F2 para focar campos;
desfaz/refaz; busca contas e notas; escolhe cores e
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
