import 'package:gestor_ufu/platform/module/gestor_module.dart';
import 'package:gestor_ufu/modules/inserir_documentos_sei/web_recovery_skill.dart';

const webProcessSkill = ModuleSkill(
  title: 'Criar Ações na Web',
  summary:
      'Criar pela interface ou pela IA processos reutilizáveis com ações em componentes HTML e lotes JSON.',
  body: '''$webRecoverySkill
## Recuperação automática
Configurar processo permite ativar recuperação, agente, aprendizado e atualização
de etapas; limitar tentativas, chamadas por execução, tempo e contexto enviado.
Usa o provedor/modelo da conta selecionada no Agente; não fornece ferramentas
irrestritas ao modelo. A IA escolhe um componente observado ou se abstém.
Etapas podem ter postcondition {selector,text,framePath,timeoutSeconds},
validada exclusivamente no quadro indicado, e alternatives [{selector,framePath}].
Para ações com efeito, uma correção só é executada com pós-condição cadastrada.
Resultado externo incerto nunca é reenviado sem verificação ou autorização explícita.
Histórico de recuperação mostra versões e Restaurar versão revoga o aprendizado.
Pela IA: acoesWeb.historicoRecuperacao {processId} e
acoesWeb.reverterRecuperacao {processId,eventId}.
Um limite esgotado preserva o progresso para Retomar; senhas/MFA/CAPTCHA
continuam exigindo a pessoa no site. Nunca marque liberação ou assinatura
como concluída porque apenas preencheu seus campos.

## Processo configurável
O botão Proposição de PIVIC abre um cadastro guiado persistente por proposta,
com PDF, chamada, coordenador, unidade, até três alunos, roteiro de oito etapas,
assinaturas conforme orientador servidor/substituto ou pós-graduando, datas de
recebimento e prazos de 30 dias, número SEI e registro da declaração.
O limite local é cinco propostas por coordenador/chamada. O roteiro acompanha
ações realizadas pelo usuário no SEI; não executa assinaturas ou encaminhamentos.
Novo processo: nome, URL http/https, texto que confirma a conclusão (opcional),
intervalo entre registros e pasta de resultados. Cada etapa tem action,
selector (ID, #id ou CSS), target (nome visível, ver Localizador), value (texto
ou {{campo}} do lote), nome, tempo limite e window (aba). A interface permite selecionar o componente no navegador e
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
read: extrai texto no resultado (saveAs grava num campo do registro, ver
Retomar); upload: anexa o arquivo de value;
navigate: abre URL em value; pause: espera os segundos de value (até 60);
fillEditor: preenche texto formatado num editor CKEditor 5 (ver abaixo).
saveEditor: clica em Salvar do editor (nunca em Assinar) e aguarda a
confirmação; sem alterações pendentes, conclui sem salvar ("nada a salvar"),
então retomar a partir dela é seguro. selector opcional, como em fillEditor.
transform: none, digits, trim, upper, lower. {{campo|upper}} aplica o ajuste só
àquele campo (aceita os mesmos ajustes, encadeáveis: {{campo|trim|upper}}).
framePath é a sequência de quadros internos até o componente, pelo id/name do
iframe (ex.: ["ifrConteudoVisualizacao"]); números são índices (formato
antigo, aceito). A seleção visual grava os nomes e o target.

## Localizador (todas as ações com componente)
O componente é procurado de novo a cada 250 ms até timeoutSeconds, com os
quadros resolvidos na hora (o SEI recria a árvore e a visualização depois de
salvar). Primeiro no quadro de framePath; passado um tempo de tolerância (40%
do tempo limite, entre 1,5 e 8 s) ou se esse quadro não existe, em todos os
quadros da página, inclusive aninhados. framePath é preferência, não
obrigação. Espera documentos carregando e telas de "Aguarde" (#divInfraAvisoFundo,
.blockOverlay, aria-busy ou overlay de loading/carregando cobrindo a página)
até 60% do tempo, para não clicar sob o aviso.
target: nome que a pessoa vê ("Incluir Documento", "Salvar", "Público").
Comparado, nesta ordem de preferência, com title, aria-label, alt/title da
imagem dentro de link/botão, texto visível, rótulo (label for), placeholder,
value de botão e dicas (data-original-title/data-title), sem diferenciar
acentos, maiúsculas e espaços; igual vale mais que "contém". Com selector e
target, vale o elemento que satisfaz os dois; se só um achar, usa esse (nome
exato prevalece sobre um seletor que aponta para outro elemento). selector
pode ficar vazio quando há target. Para ícones do SEI, use os dois: selector
#divArvoreAcoes a[href*="documento_escolher_tipo"], target "Incluir Documento"
e framePath ["ifrConteudoVisualizacao"].
Rádio/checkbox escondidos pelo estilo (SEI #optPublico): click/check clicam o
label[for] ou o ancestral clicável visível; check/uncheck conferem o estado e,
se não mudou, tentam o rótulo (marcacao_nao_aplicada se ainda não mudou).
Ajuste automático: achado em outro quadro, ou pelo target quando o selector
falhou, a etapa ganha fix {selector, framePath, reason, at, applied}. Padrão:
sugestão (a etapa não muda); com autoApplyFixes true no processo, a etapa é
corrigida na hora e os próximos registros já usam o ajuste. A aba Etapas mostra
Aceitar/Descartar (ou Desfazer); pela IA, acoesWeb.ajusteEtapa {processId,
stepId, accept}. O log da execução diz como o componente foi achado
("localizado por target ...").
Sem o componente, a mensagem lista os parecidos e a pasta do registro guarda o
HTML de cada quadro (erro_frame_<nome>.html) e erro_candidatos.json. Para
investigar sem executar: acoesWeb.localizar {processId, selector?, target?,
framePath?, action?} diz em que quadro cada elemento está (sem clicar) e, sem
nenhum, os parecidos; acoesWeb.capturarPagina {processId, path?} salva HTML de
todos os quadros e a captura de tela da página aberta.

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

## Retomar, reabrir e duplicidade
Cada registro guarda o progresso a cada etapa concluída: lastCompletedStepId,
lastCompletedStepIndex (começa em 0), failedStepId/failedStepIndex (etapa que
falhou ou foi interrompida). listar devolve também, por registro, statusText
("Falhou na etapa 14/24 · Incluir Documento", "Interrompido na etapa ..."),
lastCompletedStep, failedStep e resumeStep ({id, number, name}; number começa
em 1, como na interface) e createdOnSite (etapas createsRecord pelas quais o
registro já passou, com a prova: valor lido depois delas ou etapa concluída).
read com saveAs (ex.: ler_numero_processo com saveAs processo_sei) grava o valor
em values.processo_sei, além de extracted; o campo vira {{processo_sei}} nas
etapas seguintes, aparece no lote e vai para exportarDados/listar, de onde pode
ser copiado para o lote de outro processo (ex.: TCC SEI · 2). Ao definir saveAs,
os registros que já tinham lido o valor (extracted) recebem o campo na hora;
salvarProcesso/adicionarEtapa/atualizarEtapa devolvem esses campos em filled.
Retomar (retomarRegistro, ou executarProcesso com startStepId): as etapas
anteriores não rodam, nada criado antes é refeito e os valores lidos antes
continuam valendo. Sem fromStepId, retoma de onde parou: a etapa que falhou ou
a seguinte à última concluída (em execuções antigas, sem progresso gravado, a
seguinte à última etapa read com valor). Etapas com runOnResume
(reposicionamento) rodam antes da etapa inicial ao retomar, para levar o
navegador à tela certa; na execução normal rodam na sua posição, então devem ser
inofensivas ali. Exemplo SEI, logo depois da leitura do número: fill
#txtPesquisaRapida com {{processo_sei}}, key Enter e waitText do número na
árvore (framePath [0]), as três com runOnResume. Se uma delas falhar, o registro
continua retomável na mesma etapa inicial. endStepId para depois de uma etapa
(o registro fica "Interrompido" e retoma na seguinte).
createsRecord marca etapas que criam cadastro no site (no TCC: processo_salvar e
documento_salvar). Repetir uma delas para um registro que já passou por ela
(progresso, valor lido depois dela ou campo saveAs preenchido) falha com
duplicidade antes de abrir o navegador, dizendo o que já foi criado e a etapa
sugerida para retomar; allowDuplicate=true confirma criar outro. skipIfField
pula a etapa quando o campo está preenchido (ex.: skipIfField processo_sei na
etapa que cria o processo).
Quando usar: o registro falhou ou parou depois de criar algo no site → retomar
(de onde parou ou da etapa escolhida). Nada foi criado, ou a pessoa quer de fato
outro cadastro → reabrirRegistro (volta a pendente e roda desde a etapa 1;
com cadastro já criado exige allowDuplicate). Editar um registro (salvarRegistro)
volta a pendente mas mantém progresso e valores lidos, e a proteção continua.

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
Para o salvamento aparecer como etapa própria (e poder retomar nele), use
fillEditor com save=false seguido de uma etapa saveEditor na mesma aba
(window vazio). Ao incluir saveEditor num processo, todos os computadores
precisam do Gestor 1.1.84 ou mais novo (versões antigas não carregam a ação).
A automação NUNCA assina. O registro termina em "Aguardando revisão/assinatura"
(status awaiting), não é executado de novo e concluirRegistro o marca como
concluído depois que a pessoa revisar e assinar no site.
Fluxo SEI típico: etapas que criam o documento e clicam Salvar em Gerar
Documento; depois fillEditor com window "nova" e saveEditor (ou save=true). Se o editor não abrir sozinho,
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

## Avisos do site (alert, confirm)
Um aviso aberto pelo site trava a aba até alguém responder (cliques, leituras e
capturas esperariam para sempre). O executor responde na hora e anota no log:
alert → OK; sair da página (beforeunload) → Sair; confirmação (confirm/prompt)
→ Cancelar, ou OK se a etapa que a abriu tem acceptDialog true ("Aceitar
confirmação do site", só para ações que mexem num componente). Se uma etapa
falhar, a mensagem traz "O site mostrou: ..." com os avisos dela e da anterior
(ex.: validação depois de Salvar). Sem resposta do navegador numa operação
(tempo limite da etapa ×2 + folga), a etapa falha com navegador_sem_resposta e
o registro fica retomável; o registro nunca fica "Em execução" para sempre.

## Pela IA
acoesWeb.listar retorna processos, etapas, registros e resultados; processId
filtra um processo e summary true devolve só etapas (número, id, nome, ação) e
a situação dos registros (use para economizar).
acoesWeb.salvarProcesso recebe process:{name,url,steps,documentTemplate,
successText,...}; omitir id cria um processo, informar id atualiza. steps pode
ser uma sequência completa (cada etapa aceita window e, em fillEditor, save).
acoesWeb.adicionarEtapa, atualizarEtapa, reordenarEtapas (stepIds), removerEtapa
permitem montar a sequência aos poucos. Use processId de listar e os IDs das etapas.
Cada etapa aceita também target, saveAs (read), runOnResume, createsRecord,
skipIfField e acceptDialog. Prefira target em ícones e botões (o nome que a pessoa vê) e
framePath pelo nome do iframe.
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
modeloPalmelo cria as sete etapas de preenchimento, o clique Enviar e a
conferência da resposta registrada da rotina de referência, sem incluir nomes,
telefones, endereços nem outros dados reais. O Google Forms às vezes ignora
hl=pt_BR e mostra a página em inglês ("Submit", "Your response has been
recorded"): por isso o clique usa [jsname="M2UYVd"] (o botão de envio, sem
depender do texto) e a conferência espera o link a[href*="usp=form_confirm"]
("Enviar outra resposta"/"Submit another response"), não um texto da página.
Em sites que mudam de idioma, prefira seletores e atributos estáveis a
texto visível em click.value e em successText.

## Execução
abrirSite abre navegador dedicado por processo; o usuário faz login nele.
selecionarElemento aguarda um clique no componente, sem realizar esse clique
no site (Esc cancela). executarProcesso exige confirmação e executa somente
registros pendentes, na ordem das etapas. recordIds restringe os registros.
startStepId (ou startStepNumber, 1 = primeira) começa numa etapa e endStepId
(ou endStepNumber) para depois de outra; com etapa inicial, recordIds pode
trazer registros falhos ou interrompidos. retomarRegistro {processId, recordId,
fromStepId?} retoma um registro (também exige confirmação).
Pelo agente, executarProcesso e retomarRegistro funcionam como o botão da
tela: esperam até waitSeconds (padrão 60) e, se a execução continuar, devolvem
running=true com a etapa atual; ela segue no navegador e a tela mostra o
progresso e o botão Parar. Acompanhe com acoesWeb.status {waitSeconds até 300}
(busy, stage, progress, log, lastRun com contagens/pasta/erro e os registros) e
não dispare outra execução enquanto busy (em_execucao).
Sem lote, há uma execução única. Sem successText, sucesso significa etapas
concluídas, sem afirmar que o site confirmou o cadastro.
parar (botão Parar ou acoesWeb.parar {waitSeconds}) encerra na hora a espera da
etapa atual (a ação já enviada ao site pode ter acontecido: o registro fica em
"Conferir resultado" e retoma nela). Etapa createsRecord não é abandonada no
meio: a execução para logo depois dela, com o progresso gravado; nesse caso
parar devolve stopped=false e status confirma o fim. Uma execução interrompida
exige conferência.
Para executar de novo desde a etapa 1 vários registros (inclusive concluídos),
executarProcesso com restart=true (com recordIds, só esses; sem, todos do
lote); na tela, "Executar todos do início" / "Executar seleção do início".
Para repetir um registro desde o início, reabrirRegistro (com confirmação) o
torna pendente; se ele já criou algo no site, prefira retomarRegistro.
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
Erros: processo_nao_encontrado, sem_etapas, sem_pendentes, sem_progresso,
duplicidade, etapa_nao_encontrada, campo_ausente,
modelo_vazio, url_invalida, seletor_vazio, etapa_invalida, janela_invalida,
janela_ausente, transformacao_invalida, tecla_invalida, em_execucao,
dados_invalidos, elemento_ausente, seletor_invalido, preenchimento_incompleto,
opcao_ausente, quadro_ausente, marcacao_nao_aplicada, ajuste_ausente,
indisponivel, editor_ausente, editor_ambiguo,
editor_somente_leitura, formatacao_divergente, salvar_indisponivel,
salvamento_nao_confirmado, registro_nao_encontrado, navegador_sem_resposta,
cancelado.
''',
);
