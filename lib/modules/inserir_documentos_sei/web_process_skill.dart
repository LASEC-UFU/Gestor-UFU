import 'package:gestor_ufu/platform/module/gestor_module.dart';

const webProcessSkill = ModuleSkill(
  title: 'Criar Ações na Web',
  summary:
      'Criar pela interface ou pela IA processos reutilizáveis com ações em componentes HTML e lotes JSON.',
  body: '''
## Processo configurável
Novo processo: nome, URL http/https, texto que confirma a conclusão (opcional),
intervalo entre registros e pasta de resultados. Cada etapa tem action,
selector (ID, #id ou CSS), value (texto ou {{campo}} do lote), nome, tempo limite
e window (aba). A interface permite selecionar o componente no navegador e
reordenar etapas. Usar processo como modelo permite escolher qualquer processo
já cadastrado, dar outro nome e, opcionalmente, copiar seu lote como novos
registros pendentes. O ID interno do módulo continua inserir-documentos-sei
para preservar cadastros.

## Ações
fill: limpa e preenche; type: digita tecla a tecla (ver Autocompletar);
click: clica (value opcional: texto visível exato do elemento, aguardado até o
tempo limite); key: pressiona uma tecla (value: Enter, Tab, Escape, ArrowDown,
ArrowUp, ArrowLeft, ArrowRight, Backspace, Delete, Home, End, PageUp, PageDown,
Space) no selector ou, sem selector, no componente em foco;
select: escolhe opção por valor ou rótulo; check/uncheck: marca/desmarca;
wait: aguarda componente visível; waitText: aguarda texto em selector;
read: extrai texto no resultado; upload: anexa o arquivo de value;
navigate: abre URL em value; pause: espera os segundos de value (até 60);
fillEditor: preenche texto formatado num editor CKEditor 5 (ver abaixo).
transform: none, digits, trim, upper, lower. {{campo|upper}} aplica o ajuste só
àquele campo (aceita os mesmos ajustes, encadeáveis: {{campo|trim|upper}}).
framePath é a sequência de índices dos quadros internos, capturada
automaticamente pela seleção visual; type, key e click respeitam framePath e
window como as outras ações.

## Autocompletar (campos de busca com sugestões)
Campos que buscam sugestões no servidor enquanto a pessoa digita (no SEI,
class infraAutoCompletar, como #txtInteressadoProcedimento e #txtUnidade) só
consultam em eventos reais de teclado. Use type (não fill): ele seleciona e
apaga o conteúdo com Backspace e digita cada caractere com keydown/keypress/
input/keyup e 80 ms entre teclas; depois confere o valor do campo. Para
escolher a sugestão, um click com value = texto exato da sugestão: ele aguarda
até timeoutSeconds a lista chegar e compara o texto visível normalizado
(innerText, espaços colapsados), não o HTML — "...Automação (<b>COCCA</b>)"
casa com "...Automação (COCCA)". Além do selector, procura na lista de
sugestões do último campo digitado no mesmo quadro (aria-controls/aria-owns ou
#divInfraAjax<id do campo>, a lista do SEI). Entre elementos aninhados com o
mesmo texto (li > a), clica no mais interno. Seletor sugerido no SEI:
"#divInfraAjaxtxtInteressadoProcedimento li, #divInfraAjaxtxtInteressadoProcedimento a,
#divInfraAjaxtxtInteressadoProcedimento div". Alternativa por teclado: wait no
item da lista, key ArrowDown e key Enter. Depois, um waitText no componente que
recebe a escolha (ex.: #selInteressadosProcedimento) confere o resultado.

## Abas e janelas (window)
Vazio: a etapa roda na mesma aba da anterior. "nova": aguarda a aba/janela que
o site abriu durante este registro (ex.: o editor que o SEI abre sozinho depois
de Salvar em Gerar Documento) e executa nela esta etapa e as seguintes.
"original": volta à aba inicial do processo. No fim de cada registro o executor
volta à aba original; as abas abertas pelo site ficam abertas para revisão.
successText é procurado na aba da última etapa.

## Texto formatado (fillEditor)
Substitui o conteúdo de uma raiz do CKEditor 5 (inclusive multi-root, como o
editor do SEI) por HTML: parágrafos <p class="...">, negrito <strong>, linha em
branco <p class="...">&nbsp;</p>. value é o modelo HTML com {{campos}}; vazio
usa o documentTemplate do processo. Os valores do lote são escapados (& < >)
antes de entrar no HTML; transform vale para cada campo, não para o HTML.
selector é opcional: vazio usa a única área .ck-editor__editable com
contenteditable=true de nível superior (no SEI, só o corpo é editável; as raízes
txaEditor_N mudam de número). Depois de preencher, o executor relê a raiz
(getData com rootName) e confere texto, classes dos parágrafos e negrito.
save=false (padrão): o texto fica no editor para a pessoa revisar e salvar.
save=true: clica em Salvar da barra do editor e aguarda a confirmação.
A automação NUNCA assina. O registro termina em "Aguardando revisão/assinatura"
(status awaiting), não é executado de novo e concluirRegistro o marca como
concluído depois que a pessoa revisar e assinar no site.
Fluxo SEI típico: etapas que criam o documento e clicam Salvar em Gerar
Documento; depois fillEditor com window "nova". Se o editor não abrir sozinho,
antes um click em a[onclick*="editarConteudo"] (#divArvoreAcoes, no quadro
#ifrConteudoVisualizacao). Para conferir a gravação na árvore, um waitText com
window "original" (ex.: "versão" no quadro da visualização).

## Modelo do documento
documentTemplate (por processo) guarda o HTML com {{campos}}. Na interface:
Configuração > Modelo do documento, com prévia formatada (com campos ou com um
registro do lote), lista dos {{campos}} e aviso dos registros sem algum campo.
A execução não começa se algum registro não tiver um campo usado pelas etapas
ou pelo modelo, ou se ele estiver vazio (campo_ausente, com o nome do registro e
os campos que faltam): um valor vazio geraria um cadastro incompleto no site.

## Pela IA
acoesWeb.listar retorna processos, etapas, registros e resultados.
acoesWeb.salvarProcesso recebe process:{name,url,steps,documentTemplate,
successText,...}; omitir id cria um processo, informar id atualiza. steps pode
ser uma sequência completa (cada etapa aceita window e, em fillEditor, save).
acoesWeb.adicionarEtapa, atualizarEtapa, reordenarEtapas (stepIds), removerEtapa
permitem montar a sequência aos poucos. Use processId de listar e os IDs das etapas.
acoesWeb.salvarModeloDocumento grava só o documentTemplate e devolve os campos
usados e os registros sem algum deles. acoesWeb.previaModelo devolve o HTML do
modelo preenchido com recordId (escapado, como vai ao editor) e os ausentes.
acoesWeb.concluirRegistro marca como concluído um registro aguardando revisão.
acoesWeb.duplicarProcesso recebe processId, name opcional e includeData (false
por padrão). A cópia tem novo ID e não herda resultados ou sessão do navegador.
acoesWeb.salvarRegistro recebe values e recordId opcional. importarDados lê uma
lista JSON de objetos; os campos são livres. exportarDados gera dados.json.
exportarProcesso/importarProcesso compartilham configuração, etapas e o modelo
do documento, sem o lote.
modeloPalmelo cria as sete etapas de preenchimento e o clique Enviar da rotina
de referência, sem incluir nomes, telefones, endereços nem outros dados reais.

## Execução
abrirSite abre navegador dedicado por processo; o usuário faz login nele.
selecionarElemento aguarda um clique no componente, sem realizar esse clique
no site (Esc cancela). executarProcesso exige confirmação e executa somente
registros pendentes, na ordem das etapas. recordIds restringe os registros.
Sem lote, há uma execução única. Sem successText, sucesso significa etapas
concluídas, sem afirmar que o site confirmou o cadastro.
parar interrompe após a etapa atual. Uma execução interrompida exige conferência.
Para repetir um registro, reabrirRegistro (com confirmação) o torna pendente.
Não repita automaticamente registros concluídos, aguardando revisão ou envios
sem confirmação.
Os arquivos antes/depois/erro (.html/.png/.url) de cada aba usada ficam na pasta
do registro: a aba original sem sufixo e as outras como antes_aba2, depois_aba2,
erro_aba2. rede.json (com "aba" nas requisições de outras abas) e resumo.json
ficam na pasta da execução. A rede registra metadados, sem cookies/cabeçalhos.
As sessões de login ficam no perfil local do navegador, fora do banco e dos exports.

## Banco e erros
inserir_documentos_sei.projects.v1 guarda processos, etapas, modelos e lotes.
Não colocar senhas ou cookies em valores fixos: o login é feito no navegador.
Erros: processo_nao_encontrado, sem_etapas, sem_pendentes, campo_ausente,
modelo_vazio, url_invalida, seletor_vazio, etapa_invalida, janela_invalida,
janela_ausente, transformacao_invalida, tecla_invalida, em_execucao,
dados_invalidos, elemento_ausente, seletor_invalido, preenchimento_incompleto,
opcao_ausente, quadro_ausente, editor_ausente, editor_ambiguo,
editor_somente_leitura, formatacao_divergente, salvar_indisponivel,
salvamento_nao_confirmado, registro_nao_encontrado, cancelado.
''',
);
