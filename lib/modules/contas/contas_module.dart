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
Inserir lançamento abre outra linha no editor. A projeção automática de
Recalcular anotação e parcelas só atua no Previsto. A rotina do agente abaixo
orienta o registro documentado, parcela por parcela, no Realizado. O editor
envia parcelas fora do ano para classificação pendente.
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
ficam no rodapé. Arraste uma aba para a esquerda ou para a direita para mudar
a ordem; a aba ativa é mantida e Desfazer restaura a posição. Esc cancela o
arraste. Rascunhos pendentes usam Salvar/Não salvar/Cancelar antes de mover.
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

## Como o agente deve lançar holerites, cartão e extratos

### Regra de planejamento da aba

Antes de lançar, confira sheets[índice].planningPolicy. Quando plannedOnly for
true, grave ou atualize somente o Previsto da aba. Isso vale também para parcelas
futuras já contratadas. Mantenha o Realizado sem lançamentos e aguarde nova
instrução explícita para preenchê-lo. Reaproveite o id de cada parcela para
atualizar valor ou descrição sem duplicação. Esta regra específica da aba tem
precedência sobre os destinos padrão de Realizado descritos abaixo. Uma
autorização de limpeza de um ano não se estende aos demais anos da pasta.

### Completar o Previsto usando o histórico, preservando o modelo

Quando o usuário pedir apenas preenchimento e alinhamento, mantenha a pasta
existente: ordem das abas e linhas, cards, áreas, distribuições, dimensões,
mesclagens, fórmulas de totalização e lógica dos cálculos. Não refaça o modelo,
não crie outra estrutura e não mova os lançamentos realizados. Trabalhe nas
células previstas já disponíveis, preservando preenchimentos manuais.

- Crédito Realizado mantém descrição e valor em campos separados por item e
  mês. No Crédito Previsto, a descrição aparece uma vez na identificação
  inicial da linha; nos meses seguintes aparecem somente os valores. Não
  repita a descrição visível em cada mês. Preserve as descrições técnicas nas
  anotações, com os ids e parcelas, para deduplicar e permitir renomeações.
  Não transforme um pedido de alinhamento em redistribuição das compras.
- Se settings.referenceDescriptions for plain, mantenha só o nome da rubrica
  ou a descrição escolhida pelo usuário no texto visível. Não acrescente
  “estimado”, explicações de origem ou avisos repetidos à Descrição. Preserve
  a procedência nos campos técnicos banco/tipo/id da anotação e sourceGroup
  da célula. Não remova valores, parcelas ou identificadores para limpar o texto.
- Quando o usuário solicitar expressamente preencher meses transcorridos por
  referência, os itens sem holerite próprio usam tipo referencia-realizado e
  origem REF-XLSM, distinguindo-os dos itens comprovados nos dados técnicos.
  Receber um arquivo por si só não autoriza essa extrapolação. Ao chegar o
  comprovante daquela competência, concilie e atualize a ocorrência existente;
  não some novamente o valor nem trate a referência como documento de pagamento.
  Preserve os meses já comprovados e a regra de deixar o Realizado futuro vazio.
- Ao receber holerite autorizado para preenchimento, confira também o
  Previsto de Rendimentos UFU e de Descontos UFU da competência. Complete
  as lacunas documentadas, rubricando proventos e descontos e conciliando
  com os totais do comprovante. O Realizado continua seguindo o documento.
  O mesmo vale ao revisar holerites anteriores. Não ignore os descontos
  previstos por já ter registrado o Realizado.
- Prioridade dos holerites: quando o usuário definir que sempre prevalece o
  mais recente, registre settings.payrollSourcePriority = latest-payslip na
  pasta e siga essa preferência nas próximas inserções. Valores de rubricas
  UFU documentados prevalecem sobre planilhas de referência e estimativas
  antigas. Atualize proventos e descontos juntos, conciliando bruto, descontos
  e líquido; não mantenha uma previsão antiga só porque já estava preenchida.
  Compare competência, tipo de folha e eventual retificação, não a ordem de
  recebimento nem o nome do arquivo. Uma cópia do mesmo holerite não é novidade.
- No Realizado, use a versão válida mais recente de cada competência: a folha
  de dezembro não substitui a de setembro. Uma retificação da mesma folha
  atualiza as ocorrências existentes por identidade; uma folha suplementar
  não substitui automaticamente a normal. No Previsto, use a última folha
  normal para a base recorrente dos meses ainda sem comprovante próprio.
  Atualize previsões derivadas quando chegar uma folha nova, conservando a
  descrição personalizada e o id da ocorrência. Não some de novo a rubrica.
  Respeite a aba somente Previsto e os meses já documentados, sem transformar
  uma projeção em pagamento confirmado.
- Se o par mensal já contém descrição/valor do Realizado, não use a posição
  de descrição para gravar um valor previsto. Localize o campo de planejamento
  existente. Um total previsto disponível pode espelhar o subtotal realizado
  documentado por fórmula, com uma nota explicando a origem, sem duplicar
  receitas nem alterar o par dos itens. Se não houver espaço compatível com
  o modelo, peça orientação antes de criar linhas ou converter cards.
- Planejar outro ano por histórico exige pedido do usuário, como o orçamento
  de 2027 baseado em 2026. Nesse caso, estimativas são permitidas no Previsto:
  registre fonte, ano/mês de referência, método e pendências na anotação.
  Não transforme essas estimativas em pagamentos confirmados ou em parcelas
  contratadas. Na aba somente Previsto, o Realizado permanece intacto.
- Primeiro preserve parcelas futuras e previsões existentes. Para rubricas
  fixas, use a última folha normal disponível, desconsiderando acertos únicos.
  Para gastos variáveis, use o mês equivalente do histórico quando coberto;
  para uma conta recorrente sem referência naquele mês, explicite a base
  usada, como a média dos meses observados. Mês sem extrato não comprova
  despesa zero. Não presuma reajustes, novos empréstimos ou compras futuras.
- Trate cada mês separadamente: férias, adicional de férias, 13º, adiantamentos
  e sua compensação, contribuições e IR incidentes não são rubricas mensais.
  Preserve a sazonalidade observada como estimativa identificada; confira
  competências e efeitos opostos de adiantamento/compensação. Informação
  insuficiente sobre calendário ou continuidade fica pendente de confirmação.
  Um consignado que deixou de constar da folha recente não deve ser reativado
  automaticamente. Confira a correspondência de empréstimos homônimos.
- Revise todas as categorias já existentes, inclusive Filhos, Saúde, Moradia,
  Transporte e Serviços. Nome de pessoa em PIX ou nome genérico de loja não
  comprova beneficiário ou finalidade. Sem base identificável, mantenha o
  valor em aberto, sinalize a pendência e pergunte valor e frequência; não
  invente valores nem declare o planejamento completo com categorias sem base.
- Evite dupla contagem: um gasto previsto numa categoria específica não deve
  compor também a estimativa residual de Eventuais Crédito/Débito. Não some
  novamente uma parcela já programada. Exclua pagamentos de fatura,
  transferências próprias e movimentações de reserva da projeção de consumo.
  Estornos e encargos excepcionais não viram despesa recorrente por cópia.
- Quando o usuário identificar uma compra por um nome amigável (por exemplo,
  geladeira com descrição de estabelecimento na fatura), concilie a série
  existente e mantenha seus ids, datas, parcelas e valores documentados.
  Preserve esse nome na Descrição da anotação para a próxima leitura reconhecer
  a mesma compra; não crie uma regra genérica para todas as compras da loja.
  Se a previsão for preenchida numa linha específica já existente, retire a
  mesma ocorrência do agregado Eventuais, preservando o total e o restante
  das notas. Compare os ids em toda a área antes/depois: cada parcela deve
  aparecer uma vez. Não modifique o Realizado apenas por identificar a compra.
  Confira a última parcela documentada e pare na parcela final contratada;
  não repita no ano seguinte uma compra já encerrada. Diferenças entre primeira
  parcela e demais parcelas não autorizam uniformizar os valores por suposição.
- Ao terminar, compare o Realizado e os metadados estruturais antes/depois,
  confira as somas mensais e anuais, e apresente os preenchimentos documentados,
  as estimativas históricas, as previsões preservadas e as pendências. Repetir
  a análise deve atualizar a mesma previsão, sem acrescentá-la de novo.

### Preparação do documento e do destino

1. Carregue a skill contas e consulte list_commands. Receber um arquivo autoriza
   analisá-lo; lançar exige um pedido de preenchimento ou autorização já dada
   para aquele lote. Mostre a prévia por competência, conta, área e valor.
   Aproveite a autorização já dada quando o destino e os dados estiverem claros.
   Respeite a confirmação exigida pelo comando e pergunte somente sobre o que
   mudaria o lançamento.
2. Identifique se é holerite, fatura de crédito, comprovante de débito ou extrato
   de conta. Extraia ano, competência, meio de pagamento comprovado,
   identificação estável da origem, descrição original, valor, sinal e
   parcela atual/total. Separe data da compra, competência de cobrança e
   data de pagamento. Em PDF sem texto útil, use OCR; se a leitura estiver
   incerta, peça o trecho legível. Em planilhas, leia o cabeçalho e apenas
   as abas e linhas relevantes.
3. Use contas.importarExtrato para colocar OFX, CSV ou PDF de extrato bancário
   na fila de classificação, quando essa for a ação solicitada. A fila não
   comprova lançamento. Se já houver item pendente correspondente, concilie-o
   antes de escrever diretamente para evitar lançamento posterior em dobro.
   contas.importar substitui a pasta inteira e serve para Excel/JSON da pasta.
   Não existe comando de importação de holerite nem de edição de anotações:
   para lançamentos diretos autorizados, leia contas.workbook.v1 e use
   patch_json nos campos necessários.
4. Localize a aba do ano, o caminho do card e o nome da linha na pasta real.
   Procure Rend./Desc. Eventuais como card pai e Eventuais Crédito ou
   Eventuais Débito como conta filha. Confira homônimos e a área do card.
   Se o destino estiver ausente ou ambíguo, mostre as opções ou deixe o item
   pendente. Não crie uma aba, conta ou card por dedução.

### Destinos e competência

- Holerite. Lance cada provento no Realizado de Rendimentos UFU e cada desconto
  no Realizado de Descontos UFU. Complete também as lacunas do Previsto
  quando o documento der base, preservando o modelo. Use a competência do holerite ou a regra
  de competência já definida pelo usuário para a pasta. Se a data de depósito
  divergir e a regra não estiver clara, pergunte. Registre uma anotação por
  rubrica, com código/nome, valor e parcela quando comprovada. Compare a soma
  de proventos e descontos com o líquido. O depósito do salário serve para
  conciliação, sem novo lançamento do líquido. Uma rubrica parcelada serve
  para identificar a ocorrência do holerite; no Realizado, aguarde cada
  competência para lançar as demais rubricas. A previsão por histórico
  expressamente solicitada segue as regras de planejamento acima.
- Cartão de crédito. Use o mês e o ano do pagamento efetivo da fatura
  para as suas compras em Despesas Crédito > Realizado (ou Despesas Credito).
  Se a compra foi feita em dezembro, entrou na fatura de janeiro e a fatura
  foi paga em fevereiro, a parcela entra em fevereiro. A data da compra, o
  mês impresso na fatura, o vencimento e a data de leitura não substituem a
  data do pagamento. Confirme o vínculo com o comprovante ou extrato, sem
  lançar o pagamento da fatura como uma segunda despesa. Se a data do
  pagamento não estiver disponível, mantenha a confirmação pendente. Use
  um mês programado só quando houver cronograma comprovado.
- Compra parcelada já efetuada no crédito. Registre cada parcela comprovada
  em Despesas Crédito > Realizado. Para as futuras, use o mês programado
  de pagamento de cada fatura e marque a ocorrência como programada.
  Quando houver pagamento efetivo, confirme o item existente. Se o mês
  efetivo mudar, proponha realocar a mesma ocorrência; não duplique.
  Em Rend./Desc. Eventuais > Eventuais Crédito > Previsto, cubra todos os
  meses da série com uma linha por parcela e mês, acrescentando somente
  as ocorrências que faltarem. Use o mês programado de pagamento para as
  futuras e a competência comprovada para as já pagas quando o respectivo
  Previsto estiver faltando. Preserve previsões existentes.
- Cartão de débito ou débito de compra comprovado. Lance a despesa no mês
  do débito efetivo em Despesas Débito > Realizado (ou Despesas Debito).
  Complete o Previsto em Rend./Desc. Eventuais > Eventuais Débito para cada
  parcela e mês da série, acrescentando somente o que faltar. Débito comum
  à vista é parcela única. Só programe débitos futuros se o documento
  comprovar a série e os respectivos meses. PIX ou boleto só entram nessa
  conta se a regra da pasta e o documento confirmarem esse meio como
  pagamento de uma despesa.
- Use a identificação 01/10, 02/10, 03/10 e assim sucessivamente até 10/10
  no campo parcela/total da anotação, com pelo menos dois dígitos em cada
  posição. Uma compra de 10 parcelas ocupa dez meses do Previsto se todas
  faltarem e os meses forem conhecidos. Registre 01/01 para compra única.
  Mantenha a descrição editável separada da identificação da parcela.

O cadastro de parcelas futuras no Realizado é feito item a item a partir do
cronograma confirmado da compra. Recalcular anotação projeta conforme as regras
do editor apenas no Previsto; não use esse botão para preencher o Realizado nem
para gerar as mesmas parcelas uma segunda vez. Use os valores por parcela
comprovados. Se a divisão tiver juros, centavos residuais, primeira/última
parcela diferente ou valor desconhecido, não suponha valores. Avance mês e ano
por calendário. Em dezembro, continue na aba correta do ano seguinte; se ela
não existir ou o ano não estiver autorizado, detalhe as parcelas pendentes.
Ao receber um documento que começa em 03/10, confira a série completa no
Previsto, trazendo 01/10 e 02/10 somente se houver comprovação do mês e valor
e elas ainda estiverem faltando. No Realizado, confirme ocorrências anteriores
somente com os respectivos pagamentos; deixe detalhes sem prova pendentes.

Em OFX, CREDIT/DEBIT indica entrada/saída da conta. A sigla não identifica
cartão de crédito/débito. Separe transferências, depósitos, antecipações,
estornos, juros, tarifas e o pagamento da própria fatura. Concilie o pagamento
com a fatura; contabilizar as compras e o pagamento da mesma fatura como
despesas duplica o valor. Concilie um estorno com a compra original e registre
somente o efeito comprovado; pergunte antes de cancelar parcelas agendadas se a
fonte não disser quais foram canceladas. Em despesa/desconto normalmente use
sinal negativo e em rendimento positivo, conforme a convenção da pasta.

### Identidade do lançamento e descrição editável

- Mantenha a descrição que o usuário quer ver na planilha no campo
  Descrição da anotação. Na prévia, apresente a descrição original e a
  que será gravada quando forem diferentes. Para mudar depois, abra a célula
  com duplo clique ou F2, edite Descrição e clique em Salvar. Ao reler o
  lançamento, preserve a descrição já salva, inclusive se foi corrigida pelo
  usuário. Só altere outros itens ou parcelas com indicação do alcance.
- Use o campo técnico id da anotação para identificar o lançamento
  independentemente do nome visível. Reutilize o identificador estável da
  fonte quando existir, como FITID, identificador da transação ou código
  inequívoco do item de extrato. Combine sua origem, transação/série,
  parcela e competência conforme o caso. Uma rubrica de holerite usa
  empregador, competência, código da rubrica e ocorrência quando repetida.
  Use um identificador opaco e mínimo; nunca grave número integral de cartão,
  conta, CPF, senha, imagem do documento ou o arquivo dentro da anotação.
- Se a fonte não trouxer ID, forme uma identidade determinística com uma
  origem curta, data original quando conhecida, valor em centavos, sigla
  do meio comprovado, descrição original normalizada e parcela/total.
  Se duas compras legítimas coincidirem nesses campos, procure horário,
  autorização ou outro discriminador comprovado. Sem dado que as distinga,
  pergunte. O nome do arquivo, a posição no PDF, a descrição editada ou
  somente valor/mês não identificam uma ocorrência por si.
- Use o mesmo identificador de série para relacionar parcelas quando a fonte
  permitir. Distinga cada ocorrência por sua parcela e competência. Busque
  a ocorrência por identidade e também pela conta/área de destino antes de
  lançar. A presença no Previsto não elimina o Realizado correspondente, nem
  vice-versa. Se já estiver em outra conta da mesma área, trate como possível
  duplicidade ou reclassificação em vez de inserir em mais um lugar.
- Quando a parcela programada reaparecer na fatura, confirme ou reconcilie a
  ocorrência existente no Realizado. Se valor, competência ou parcela
  divergirem, mostre a diferença antes de alterar. Anotações legadas sem
  id são candidatas à conciliação por data, valor, descrição original e
  parcela. Associe a identidade técnica se houver correspondência inequívoca
  e a conciliação estiver autorizada. Não confunda duas compras distintas só
  porque são da mesma loja. Uma regra de nome para lançamentos futuros da
  mesma loja requer pedido específico; identidade e regras de classificação
  têm funções diferentes.
- A descrição e a identidade ficam juntas na anotação da pasta
  contas.workbook.v1. A forma nativa completa é
  valor - dia/mês - descrição - parcela/total - banco - tipo - id.
  Banco e tipo podem ser rótulos curtos. No Realizado futuro use um tipo que
  indique programação, com o mesmo id para conciliar a confirmação posterior.
  Como o marcador técnico não aparece na prévia, informe também ao usuário
  quais ocorrências futuras foram programadas. O editor nativo preserva o
  sufixo técnico ao editar Descrição. Não substitua esse sufixo ao editar
  a nota por ferramenta. Evite quebra de linha na descrição e sequências
  que imitem os separadores do formato; confirme que a linha pode ser
  relida pelo editor.

### Exemplos para a prévia

- Holerite de março com R\$ 5.000 de vencimento e R\$ 800 de desconto:
  Rendimentos UFU/Realizado de março recebe +R\$ 5.000; Descontos
  UFU/Realizado recebe −R\$ 800. Um depósito de R\$ 4.200 confirma o líquido.
- Compra de dezembro na fatura de janeiro paga em fevereiro, parcelada
  em 10 vezes, com calendário de pagamentos de fevereiro a novembro:
  confirme 01/10 em fevereiro no Realizado de Despesas Crédito e programe
  02/10 em março até 10/10 em novembro no mesmo Realizado. No Previsto de
  Eventuais Crédito, confira os dez meses e acrescente uma anotação por
  parcela que faltar. Se 01/10 e 02/10 já existirem, inclua apenas 03/10 a
  10/10. Quando a próxima fatura for paga, concilie a parcela existente.
  A descrição “Material de aula” permanece mesmo se o novo documento
  voltar a trazer o nome bruto da loja.
- Compra única de R\$ 36 no débito: confirme −R\$ 36 em Despesas Débito/Realizado
  e complete Eventuais Débito/Previsto do mesmo mês se faltar. Uma segunda
  compra de R\$ 36 no mesmo estabelecimento permanece independente quando
  tiver outro identificador comprovado.

### Estrutura de lançamento por item (modelo da aba 2027)

Antes de lançar, compare a aba de destino com o modelo atual de 2027 por nomes,
áreas e metadados; os números das linhas mudam. Preserve a disposição externa:
Receita do Mês, Despesas do Mês, Balanço do Mês e Balanço Geral. Dentro de
Despesas do Mês, as categorias podem variar conforme os documentos do ano.
Não copie os valores de 2027 para outro ano nem preencha seu Realizado enquanto
planningPolicy.plannedOnly for true.

- No Previsto exclusivo, cada card interno e seus itens mostram uma única
  coluna por mês: presentationColumns e presentationHeaderColumns = planned.
  O valor fica na primeira posição do par mensal (E, H, K...); a segunda fica
  vazia e a apresentação cobre o par. Confira mesclagens antes de alterar.
  entryLayoutPolicy.plannedMonthlyColumns = 1 registra essa preferência da aba.
  Eventuais Crédito/Débito podem reunir as parcelas do mês na nota do Previsto,
  mantendo uma linha técnica e um id por parcela. Não descarte previsões já feitas.
- No Realizado por item, cada mês tem descrição à esquerda e valor à direita
  (janeiro E/F, fevereiro H/I, até dezembro AL/AM). São dois campos do mesmo
  lançamento, não duas colunas Previsto/Realizado. rows[linha] usa
  entryLayout = description-value e entryArea = actual. Em card duplo,
  cardAreas[idDoPai] deve ser actual. Não crie both para novos lançamentos.
- A descrição visível mensal deve coincidir com a descrição da única nota
  técnica da célula de valor. Uma compra, rubrica ou parcela ocupa um par
  mensal livre. A coluna C pode ficar vazia como no modelo: não repita nela uma
  descrição genérica para todas as compras do mês. Meses diferentes podem usar
  a mesma linha física com ocorrências independentes.
- Procure o id antes de escolher um espaço. Reutilize o par da ocorrência
  existente. Para nova ocorrência, use um par mensal vazio ou insira uma linha
  dentro do card correto e confira os metadados da área. Não sobrescreva os
  outros meses daquela linha. Não acumule dezenas de compras numa única nota
  do Realizado nem lance compras no subtotal do card.
- O cabeçalho do card interno do Realizado mostra um único subtotal por mês,
  mas seus itens mantêm descrição/valor. presentationColumns = both nos itens;
  presentationHeaderColumns escolhe a coluna que contém a fórmula real do
  subtotal (actual se estiver em F/I..., planned se estiver em E/H...).
  Não mude esse seletor sem conferir a fórmula. O cabeçalho principal de
  Despesas do Mês conserva os totais Previsto e Realizado.
- Proventos entram em Rendimentos UFU e descontos na área Realizado de
  Descontos UFU, também por rubrica e mês. O nome sozinho não identifica a
  área. Para notas diretas via ferramenta, grave juntos descrição visível e
  nota de valor, preservando id, data, parcela, banco e tipo. Pela interface,
  editar a descrição visível ou a Descrição do editor mantém ambas sincronizadas
  nas linhas description-value. Preserve a descrição personalizada na releitura.
- Itens de extrato ainda não conciliados permanecem em Conferência bancária,
  identificados e fora dos totais de despesas (excludeFromTotals no marcador
  do card). Saldos, transferências e pagamentos de fatura não viram novas
  despesas por estarem no extrato. Compare totais classificados separadamente.
- Ao conferir: cada nota do Realizado por item deve conter exatamente uma
  ocorrência; descrição visível e nota devem coincidir; soma das ocorrências
  deve igualar os subtotais. Compare antes/depois por mês, área, id e centavos,
  além de conferir que nenhum item previsto foi contado de novo no Realizado.
  Uma releitura idêntica deve gerar zero inclusões. Preserve estilos e fórmulas.

### Gravar e conferir

- Em cards Únicos, o mês m usa as colunas 5+3×(m−1) para Previsto e
  6+3×(m−1) para Realizado. Janeiro usa E/F e dezembro AL/AM. Em cards
  duplos confirme a área planned ou actual pelos metadados cardAreas e
  pelo conteúdo de cada célula. A área ativa é só a visualização. Linhas
  legadas em both usam colunas distintas. Em áreas exclusivas, as duas
  colunas mensais podem conter texto ou valores; respeite o par e a
  mesclagem existentes. Não grave no subtotal só por ter o nome do card:
  localize a célula que recebe as anotações e alimenta o total.
- Em sheets[índice].cells[referência].note, acrescente uma linha por
  rubrica ou parcela, com montante em unidades monetárias e duas casas
  decimais. Exemplo: -120.00 - 15/03 - Material de aula - 03/10.
  Use 01/01 para parcela única. Preserve a data conhecida. Sem dia
  comprovado, use 01/MM apenas como marcador técnico da competência e
  deixe explícito que não é a data do pagamento.
- Antes da escrita, releia as células de destino. Preserve fórmulas f,
  estilos, mesclagens, anotações livres, itens anteriores e valores manuais
  sem relação com o lote. Atualize v apenas nas células sem fórmula, pelo
  valor conciliado entre o conteúdo já contabilizado e os itens novos.
  Se um valor manual sem detalhes já representa o mesmo gasto, associe os
  detalhes sem somá-lo novamente. Se não for possível conciliar a base, não
  altere o total. Agrupe as mudanças da autorização numa operação quando a
  ferramenta permitir. Em erro parcial, releia e aplique só o que faltar.
- Confira a leitura após gravar. Informe ano e mês, caminho da conta, áreas
  Realizado e Previsto, totais independentes, itens programados, itens já
  existentes, renomeados e pendentes. Mostre a conciliação do documento sem
  expor dados sensíveis. Uma releitura idêntica deve produzir zero inclusões.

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
A projeção automática atua no Previsto. Parcelas além de
dezembro ficam pendentes. Recalcular anotação entende linhas valor, data,
descrição e parcela/total; notas livres são preservadas. A importação Excel não
executa macros e preserva fórmulas, abas, notas, cores, mesclagens, dimensões,
regras condicionais e congelamentos. BDados migra para o banco e não fica como
aba. Exportar JSON preserva o estado completo; CSV exporta valores da aba.
''',
  );
}
