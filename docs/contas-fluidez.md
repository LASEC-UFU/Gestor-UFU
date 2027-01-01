# Fluidez do painel de Contas pessoais

## Diagnóstico e comparação

Medição em Edge headless no Windows, com dados sintéticos: 256 linhas de itens,
12 meses, fórmulas e anotações; editor aberto durante 90 quadros de rolagem.
Comparação sequencial entre o código anterior e o corrigido, na mesma máquina.
Tempos variam com hardware e carga; não são limites de aprovação do CI.

| Medida | Anterior | Corrigido |
|---|---:|---:|
| Carregar a pasta de teste | 2.716 ms | 1.184 ms |
| Selecionar uma célula, média | 11,4 ms | 2,1 ms |
| Células montadas inicialmente | 6.682 | 780 |
| Varreduras de colunas durante a rolagem | 88 | 0 |
| Tempo JavaScript no trecho medido | 1.760 ms | 66 ms |
| Intervalo mediano entre quadros | 22,9 ms | 16,7 ms |
| Percentil 95 do intervalo entre quadros | 61,7 ms | 41,9 ms |
| Tarefas longas observadas | 6 | 1 |

Não houve gravações nem reconstruções integrais da grade durante a rolagem,
antes ou depois. O gargalo principal era trabalho repetido na apresentação:
`financialColumns`, conversão de endereços e seleção por varredura do DOM.
O perfil também identificou custo de layout e pintura de linhas fora da tela.

## Decisões de implementação

- Formatadores `Intl.NumberFormat` são reutilizados. Seleção usa os mapas de
  endereços; não percorre toda a grade para selecionar uma célula.
- O editor se desloca horizontalmente por transformação, sem mudar sua margem
  em cada quadro. Rolagem vertical não recalcula suas colunas ou largura.
- A partir de 120 linhas visíveis ou 1.000 células, somente a janela próxima
  ao viewport fica montada. As linhas são criadas sob demanda e os nós já
  visitados são reutilizados, preservando seleção, clipboard e formatação.
  Espaçadores representam as linhas que estão fora da tela.
- As alturas reais são medidas ao materializar as linhas. As demais usam a
  altura configurada e a altura padrão medida na janela. Fontes e textos com
  quebra são respeitados; linhas especiais ainda não visitadas podem ajustar
  a altura total quando forem medidas. Alterar formatação invalida somente
  as alturas afetadas, sem montar a planilha inteira. Mesclagens verticais sobrepostas
  formam blocos montados por inteiro, preservando a geometria do `rowSpan`.
- Linhas congeladas e editor aberto ficam montados. Rolar não desconecta o
  campo em edição, não perde foco e não grava rascunhos. Um buffer evita
  remontar linhas a cada pixel; navegação materializa o destino antes de focar.
- A consulta móvel compartilha a janela e apresenta um mês por vez. A troca
  do mês seleciona as colunas correspondentes sem modificar o cadastro.
- A ponte nativa envia a roda à posição real do cursor. O ganho do Windows
  permanece consistente para eventos direcionados e para o fallback antigo.
- Mensagens de salvamento já são snapshots isolados do WebView. A fila usa
  esses snapshots e evita um ciclo adicional de codificação/decodificação.

## Verificação

Executar a partir da raiz do repositório:

```text
python test/modules/contas_scroll_performance.py atual
python test/modules/contas_row_window_ui_check.py
python test/modules/contas_scroll_ui_check.py
python test/modules/contas_native_scroll_ui_check.py
python test/modules/contas_selection_ui_check.py
python test/modules/contas_expansion_ui_check.py
python test/modules/contas_cells_ui_check.py
python test/modules/contas_row_transfer_ui_check.py
python test/modules/contas_unified_editor_ui_check.py
python test/modules/contas_finance_workspace_ui_check.py
node --test test/modules/contas*_test.cjs
```

O benchmark grava métricas em `build/contas-scroll-atual.json`. Não usa a pasta
financeira do usuário. Os testes verificam ausência de gravações na rolagem,
altura estável, congelamento, foco e rascunho, navegação fora da janela,
arraste e desfazer, cópia de notas, fontes, mesclagens e consulta móvel.
Os testes Flutter cobrem clipboard e ponte de ponteiro; o build Windows valida
a alteração C++. O ensaio de navegador móvel não substitui medição física
de desempenho no Android ou da composição da textura do WebView no Windows.

## Reformulação da interface e expansão dos cards

A expansão conserva a própria tabela, os cabeçalhos fixos e os nós das linhas
que não mudaram. O reconciliador insere ou remove apenas os trechos afetados;
para listas grandes, a janela monta somente o destino visível, sem montar todas
as linhas para depois desmontá-las. Alturas medidas são guardadas por nó em
`WeakMap`, sem impedir sua coleta quando uma alteração de dados invalida o cache.

Os rascunhos pertencem ao editor de dados. Recolher o card que contém o editor
retém seu estado e seu nó, e expandir recupera o mesmo campo. Alterações de
apresentação não incrementam a revisão dos dados. A troca entre Visualização e
Edição atualiza manipuladores e controles estruturais, sem reconstruir células.
As animações usam opacidade por 120 ms, limitadas às linhas visíveis e respeitando
a preferência por movimento reduzido; não animam a altura de uma árvore inteira.

O teste `contas_workspace_modes_ui_check.py` verifica essas invariantes com 261
linhas e registra os tempos de 12 transições, sem impor limite dependente da
máquina. O benchmark `contas_scroll_performance.py redesign` registrou zero
reconstruções, zero gravações e zero varreduras de colunas durante a rolagem;
o intervalo mediano entre quadros foi 16,7 ms na execução local. Esses resultados
são de Edge headless, sem equivaler à medição de um dispositivo Android físico.

## Roda nativa e barra de ações

No Windows, Contas intercepta os eventos de roda do widget WebView e encaminha
as coordenadas atuais e os modificadores do sistema ao editor. O estado do Alt
vem do Windows, inclusive quando o foco de teclado está dentro do WebView.
O evento consumido não segue novamente para a roda nativa. Os demais usos do
plugin mantêm o comportamento padrão, e Ctrl/Meta continuam no caminho nativo.

O editor aplica o delta uma única vez: roda vertical e Alt na horizontal,
preservando o sentido e normalizando as coordenadas pelo viewport para DPI.
Menus e diálogos recebem sua própria rolagem; rolar sobre um campo numérico não
altera o rascunho. O botão na primeira faixa mostra/recolhe a barra de ações
atualizando somente o espaço disponível, sem recriar a tabela ou o editor.

Os testes cobrem o encaminhamento Flutter, o consumo único do plugin, o Alt
que o Flutter não recebeu, sua liberação, os dois eixos, DPI, popups e a
preservação dos dados e rascunhos. O host manual sintético usa esse mesmo
caminho para uma conferência física no Windows, sem abrir o banco do Gestor.

## Seleção de células

O clique comum atualiza a seleção uma vez. Sem editor aberto, não chama
`renderCellEditor`, não remonta a janela de linhas, não procura mesclagens por
varredura e não força leitura de geometria. Os intervalos mesclados e as linhas
visíveis são indexados ao apresentar os dados; o cálculo da soma usa essa
visibilidade já conhecida, mantendo as regras do motor.

O destaque usa uma classe na linha ativa e aplica apenas a diferença entre a
seleção anterior e a nova. A borda da célula é atualizada antes do inspetor.
A pintura de clipboard é reutilizada enquanto a origem e os nós não mudam.
Na Visualização, cliques comuns também dispensam scripts nativos de arraste.
Rascunhos sujos continuam exigindo Salvar/Não salvar/Cancelar antes de navegar.

Foi removido código obsoleto do menu de três pontos, estado e parâmetros sem
uso, verificações duplicadas e estilos do subtítulo mensal já retirado.

Comparação sequencial em Edge headless, com 600 contas, 12 meses, anotações
e mesclagens verticais, na mesma máquina:

| Medida | Antes | Depois |
| --- | ---: | ---: |
| Tempo mediano do evento de clique | 38,4 ms | 2,0 ms |
| Tempo mediano até o próximo quadro | 91,3 ms | 20,2 ms |
| Células montadas | 15.625 | 728 |
| Atualizações de seleção em 12 cliques | 35 | 12 |
| Reconstruções da janela por clique comum | 1 | 0 |

`python test/modules/contas_selection_performance.py atual` registra os tempos
e o perfil em `build/contas-selection-atual.json`. O segundo argumento opcional
aceita uma cópia anterior do editor para comparar a mesma massa sintética.
Os testes funcionais verificam as invariantes sem limites de tempo dependentes
do hardware. A medição de navegador não equivale a um ensaio físico do WebView.

## Expansão e recolhimento das seções

O perfil identificou trabalho desnecessário em `render(true)`: reconstrução
do cabeçalho e dos índices de mesclagens, leitura das células de todas as
linhas reutilizadas e criação das linhas fora da tela na primeira expansão.
As animações de opacidade em várias linhas também aumentavam o trabalho de
pintura durante a abertura.

Mudanças de visibilidade agora preservam o cabeçalho, a tabela, os índices
por linha e as mesclagens. O layout mensal tem cache separado dos nós, para
não recalcular os spans de contas ainda não materializadas. Trocar a área
de um card duplo invalida esse cache; alterações de dados e estrutura refazem
os índices. A pintura de seleção e clipboard consulta os nós existentes e
acompanha a materialização ao rolar. Linhas ocultas continuam inacessíveis
pelo índice visível.

A navegação pelas setas usa as linhas, colunas e mesclagens já indexadas.
O posicionamento das anotações consulta somente mesclagens verticais, sem
analisar novamente todas as mesclagens horizontais de cada conta. Formatar
um intervalo atualiza os nós existentes e mede as alturas afetadas conforme
necessário, sem criar todas as linhas da planilha.

Comparação sequencial em Edge headless, na mesma máquina, com 12 meses,
fórmulas, anotações e mesclagens. Primeira abertura medida uma vez por caso;
expansão e recolhimento seguintes mostram a mediana de quatro operações:

| Contas | Primeira abertura antes → depois | Expandir antes → depois | Recolher antes → depois |
| ---: | ---: | ---: | ---: |
| 80 | 227 → 86 ms | 74 → 5 ms | 11 → 4 ms |
| 600 | 1.121 → 112 ms | 92 → 8 ms | 19 → 6 ms |
| 2.000 | 1.483 → 129 ms | 188 → 15 ms | 24 → 7 ms |

O tempo mediano até o próximo quadro, incluindo o trabalho síncrono da
operação, caiu de 108 para 51 ms no caso de 600 contas e de 152 para 39 ms
no caso de 2.000. Esses resultados não representam uma garantia de 60 fps
nem uma medição física do WebView do aplicativo.

`python test/modules/contas_expansion_performance.py atual` grava tempos e
amostras de CPU em `build/contas-expansion-atual.json`. Um segundo argumento
aceita uma cópia anterior do editor. O teste funcional de expansão verifica
limites de criação de nós, reaproveitamento dos cabeçalhos e índices,
seleção/cópia de intervalos grandes, carregamento do destino de rolagem,
formatação sem materializar toda a planilha e preservação de rascunhos.
Os testes de janela, modos e cards duplos cobrem subseções, áreas, mesclagens,
congelamento, arraste/desfazer e consulta mensal no Android.

## Pausas após ciclos repetidos e salvamento nativo

A comparação anterior de expansão media principalmente `render(true)` em
navegador, sem reproduzir o custo do salvamento posterior no Windows. Isso
deixou um gargalo relevante fora da medição: 200 ms após cada mudança de
visualização, o editor enviava **toda a pasta** pela ponte WebView.

Com quatro abas anuais, 300 contas por aba e 30 itens de anotação por célula,
o payload sintético tinha aproximadamente 19 MB. Codificar e decodificar
essa mensagem no teste levou de 110 a 177 ms por ciclo. Além disso, a versão
local de `shared_preferences_windows` regrava seu arquivo completo com
`writeAsStringSync`, mesmo quando apenas uma chave pequena muda.

Expandir/recolher e alternar a área de um card agora enviam `saveView`: nome
da aba, identificação dos cabeçalhos, linhas recolhidas e área dos cards
duplos. A mesma massa produz mensagens de aproximadamente 100 bytes,
medidas entre 0 e 0,2 ms na serialização do teste. O armazenamento usa
`contas-view.json` na pasta local de suporte do aplicativo, com escrita
assíncrona em arquivo temporário e substituição do destino. Não passa pelo
arquivo de preferências financeiras do Windows.

As preferências locais são restauradas somente quando as posições, os nomes
e os IDs dos cabeçalhos correspondem ao arquivo carregado. Não contêm valores,
fórmulas ou anotações. Um salvamento de dados incorpora a visualização atual
na pasta financeira e remove esse estado separado. A consulta usa a mesma
restauração, sem regravar o cadastro. As mudanças ficam na fila de gravação
existente, preservando a ordem entre edições e preferências.

`python test/modules/contas_cumulative_performance.py atual` reproduz pausas
entre os cliques para incluir o timer de salvamento e registra cada mensagem.
O teste `contas_view_state_ui_check.py` executa 13 cliques reais com espera
posterior e exige mensagens pequenas de visualização. Os testes Dart verificam
12 gravações sucessivas do arquivo separado, preservação do arquivo financeiro,
restauração, rejeição de preferências antigas e consulta sem escrita. O teste
de serialização não substitui uma medição física de quadros no Windows.

Os controles de alinhamento usam os mesmos botões na barra de ações ou no
inspetor, conforme o painel aberto. O alinhamento afeta a célula; a prévia e
os campos de anotações permanecem à esquerda. O rodapé do editor nativo mostra
a versão e o número de compilação fornecidos pelo aplicativo em execução.

## Reatividade por célula e bloqueio global da sincronização (1.1.145)

A instalação v1.1.144 e seus assets foram conferidos. O diagnóstico leu a
pasta de Contas somente em memória, sem alterar o arquivo financeiro. A
expansão isolada não reproduziu um segundo de JavaScript. O bloqueio foi
reproduzido acrescentando à janela de teste o trabalho periódico real de
serialização/checksum dos grupos de preferências: a cada três segundos, esse
trabalho ocupava a thread da interface por 1.065–1.452 ms. Um clique nativo
durante esse intervalo demorou 910 ms para aparecer na imagem, embora seu
tratamento no editor tenha levado 6 ms.

O motor de sincronização agora guarda o snapshot canônico e o checksum de
cada grupo. Uma rodada sem mudanças reutiliza ambos. Valores alterados,
remoções, listas mutáveis e mudanças de representação JSON invalidam o cache.
Para grupos grandes, serialização e checksum são executados em `Isolate.run`,
permitindo que a interface continue recebendo eventos. O protocolo, a ordem
canônica do JSON, o SHA-256, a criptografia, a resolução de conflitos e o
intervalo da sincronização permanecem os mesmos. Testes comparam o resultado
ao formato anterior e exercitam sincronização de dois computadores.

A arquitetura da interface segue o princípio observado em
[`HartTableNotifier`](https://github.com/josuemoraisgh/process_simul/blob/main/lib/application/notifiers/hart_table_notifier.dart)
e no [`ValueListenableBuilder` das células HART](https://github.com/josuemoraisgh/process_simul/blob/main/lib/presentation/screens/hart_table/hart_table_screen.dart):
atualizar a apresentação da célula quando seu estado exibido muda, sem
reconstruir a tabela. O editor de Contas mantém seu renderer HTML compartilhado
com a consulta Android; a adaptação usa estado computado e publicação por
chave no próprio motor JavaScript, sem copiar a implementação Flutter do HART.

`ReactiveCells` registra as dependências realmente lidas durante o cálculo.
Edições invalidam a célula de origem e seus dependentes. A avaliação é
preguiçosa: cada dependente verifica as versões dos resultados de entrada;
se não mudaram, seu resultado é reutilizado. Isso também cobre fórmulas entre
abas, intervalos, referências por nome e regras condicionais. Alterar uma
fórmula refaz suas arestas; ciclos e erros são preservados e podem ser
corrigidos sem descartar o cache de toda a pasta. Renomear, mover ou inserir
linhas e outras mudanças estruturais ainda reconstroem os índices necessários.

O renderer consome as chaves afetadas, compara texto/estilo/anotação e atualiza
somente seus nós existentes. Alterações em células fora da tela são aplicadas
quando suas linhas são materializadas. Abrir/recolher publica o estado de
visibilidade, preserva tabela e cabeçalhos e atualiza apenas os controles
alterados e os nós que entram/saem da área visível. Esse caminho não chama
`render()` e não invalida cálculos.

O teste nativo usa o mesmo plugin WebView2 e a ponte de ponteiro, em um host
debug isolado. Injeta mensagens de mouse no filho Flutter e acompanha um
marcador de cor nos pixels apresentados pelo Windows após o tratamento da
expansão. Em 40 ciclos com a carga periódica de sincronização corrigida:

| Medida | Resultado |
| --- | ---: |
| Ciclos com apresentação confirmada | 40/40 |
| Tempo mediano do mouse à imagem apresentada | 101 ms |
| Percentil 95 | 129 ms |
| Maior tempo observado | 135 ms |
| Maior tratamento síncrono da expansão | 43 ms |
| Rodadas posteriores de snapshot sem alterações | 0–3 ms |

A medição foi feita nesta máquina, em host debug isolado. Reproduz o pipeline
nativo e a carga de sincronização, mas não todos os serviços da janela principal
nem garante esses tempos em qualquer equipamento. Não é uma garantia de 60 fps.
Os resultados financeiros e o armazenamento instalado não foram modificados
pelo ensaio. Os relatórios de diagnóstico ficam em `build/`, ignorados pelo Git.

Ferramentas para repetir o ensaio:

```text
flutter build windows --debug --no-pub -t test/manual/contas_expansion_webview_host.dart
# Iniciar o host com CONTAS_PROFILE_SYNC=1 para carga sintética de 16 MB.
# CONTAS_PROFILE_LEGACY_SYNC=1 reproduz o processamento anterior na thread UI.
python test/manual/contas_expansion_native_profile.py --pid PID --cycles 40 --label atual
node --test test/modules/contas_reactivity_test.cjs
python test/modules/contas_reactivity_ui_check.py
flutter test --no-pub test/preferences_snapshot_test.dart test/shared_folder_sync_test.dart
```

O host aceita opcionalmente `CONTAS_PROFILE_PREFS` para leitura de diagnóstico
de uma pasta já autorizada. Sem essa variável, usa somente dados sintéticos;
salvamentos do estado visual ficam numa pasta temporária própria. Não iniciar
o profiler antes de a janela terminar de carregar; ele exige o marcador visível
para registrar os tempos de apresentação.

## Pente fino dos ciclos após aquecimento (1.1.146)

A verificação da instalação confirmou a v1.1.145. Uma sessão sintética longa
materializou todas as linhas antes de repetir as seções. Ela confirmou que os
cálculos reativos não eram refeitos, mas ainda mostrou trabalho evitável de
apresentação: os controles dos cards duplos eram recriados, sua quantidade de
linhas era contada novamente, alturas válidas eram medidas outra vez e os
espaçadores eram descartados/recriados. Havia também uma segunda sincronização
da janela virtual mesmo quando viewport e rolagem permaneciam iguais.

As medidas agora são reutilizadas e invalidadas quando texto, fonte, modo de
edição ou dimensões mudam. Textos com quebra e cartões de consulta móvel mantêm
a medição quando seu layout pode mudar. Os controles de área permanecem nos
mesmos nós; apenas seu estado/visibilidade é atualizado. O pool de espaçadores
é vinculado à tabela por `WeakMap`, incluindo a transição para uma tabela
totalmente recolhida. Um cache de até oito estados de visibilidade evita
varreduras e identificação das bordas das seções já conhecidas. Alterações de
dados/estrutura invalidam o cache.

Pedidos repetidos de expandir/recolher todos, ou de entrar no modo já ativo,
também não reaplicam estado. A expansão percorre somente os cabeçalhos para
restaurar a área dos cards duplos, sem examinar todas as células. Mudanças de
visibilidade cancelam a inércia de rolagem que apontava para o layout anterior;
novos eventos de roda continuam iniciando a rolagem normalmente.

Comparação do mesmo trecho de 160 ciclos, após materializar 241 linhas:

| Trabalho observado | v1.1.145 | Código corrigido |
| --- | ---: | ---: |
| Avaliações de fórmula | 0 | 0 |
| Leituras de `getBoundingClientRect` | 3.720 | 0 |
| Elementos criados | 802 | 0 |
| Recontagens de linhas dos cards | 80 | 0 |
| Registros de mutação no DOM | 18.860 | 10.300 |
| Passagens de layout no navegador | 400 | 240 |

As mutações restantes incluem a entrada/saída das linhas e as mudanças
semânticas dos controles (ARIA, área ativa e altura dos espaçadores). O teste
`contas_idle_work_ui_check.py` exige zero avaliações, novas criações, leituras
de geometria, contagens e varreduras em 120 ciclos aquecidos, mais 40 ciclos
que interrompem/retomam a virtualização. Confere identidade dos controles,
limites dos caches e atualização da altura após formatação. Cem pedidos
repetidos para mostrar a área já aberta também não fazem trabalho visual.

O caminho nativo de salvamento tinha uma lacuna no diagnóstico anterior:
resolver a pasta de suporte do aplicativo no Windows consulta o caminho e os
recursos VERSIONINFO do executável. Isso era repetido em cada operação do
arquivo visual. `ContasViewStore` guarda agora o `Future<File>` resolvido e
permite nova tentativa se a resolução falhar. Os testes verificam uma chamada
ao resolvedor em várias leituras/escritas/limpezas. A fila não grava estados
visuais idênticos. O widget WebView também ignora eventos de cursor que
repetem o mesmo valor e callbacks após descarte.

O diagnóstico nativo foi ampliado com `--warm` e
`CONTAS_PROFILE_RESOLVE_PATH=1`: inclui a resolução real do caminho, mantendo
as escritas na pasta temporária isolada. A rotina aguarda o carregamento
inicial antes de recarregar o documento, evitando interromper a navegação
inicial do WebView. Na mesma máquina, 100/100 ciclos tiveram apresentação
confirmada: mediana 101,5 ms, percentil 95 de 123,9 ms e máximo de 235,2 ms.
A mediana dos primeiros 20 ciclos foi 103,5 ms, e dos últimos 20 foi 100,1 ms.
O maior handler foi 36 ms e o resolvedor nativo foi chamado uma vez. Esse
ensaio não reproduziu degradação progressiva nem elimina a possibilidade de
pausas por outros serviços ou pela apresentação de quadros no equipamento.

```text
python test/modules/contas_long_session_performance.py atual
python test/modules/contas_idle_work_ui_check.py
python test/manual/contas_expansion_native_profile.py --pid PID --cycles 100 --warm --label atual
```

## Seleção grande, destino de recolhimento e release real (1.1.147)

A instalação conferida era a v1.1.146, com o mesmo HTML do repositório. O
diagnóstico anterior manteve uma seleção pequena; isso deixava um caminho caro
sem cobertura: a soma de um intervalo grande chamava `cellValueVisible` para
cada coordenada e reinterpretava todas as mesclagens repetidamente. O resultado
da soma evitava escritas iguais no DOM, mas o cálculo inteiro já havia ocorrido.

O motor agora interpreta os limites das mesclagens uma vez e guarda uma máscara
mensal por linha. Troca da lista, alteração de tamanho e reset invalidam esse
índice. A seleção resolve o layout uma vez por linha. A interface guarda até
oito agregados, associados à seleção, aba, área, visibilidade e revisão dos
dados. Edição e reset descartam os resultados. O teste de regressão exige zero
novas avaliações da seleção/valores em 60 mudanças aquecidas, confere o total
após uma edição e verifica valores reapresentados na parte inferior da grade.

No diagnóstico em memória com 76 mudanças e seleção abrangendo a aba, o tempo
acumulado em `updateSelectionSum` caiu de 17.493 ms para 222 ms. Esse é o custo
medido da função no ensaio, não o tempo de apresentação de um clique.

Ao recolher, o destino da janela virtual é calculado com o novo comprimento
lógico, antes de reconciliar os nós. A viewport original é capturada antes de
remover linhas, evitando uma primeira montagem baseada na rolagem já limitada
pelo DOM intermediário e uma segunda montagem para restaurá-la. O teste também
confere que a posição e o intervalo montado estabilizam após recolher no fim da
grade. A troca de área invalida layouts ainda ocultos para que a próxima
materialização use a coluna correta.

O host manual aceita `CONTAS_PROFILE_PAGE=1` para executar `ContasPage`, com
cabeçalho e manipuladores reais. `KeyValueStore` usa preferências simuladas e o
arquivo visual continua numa pasta temporária. `CONTAS_PROFILE_PORT` permite
isolar o endpoint de depuração. O profiler aceita `--full-page`, `--port` e
`--select-all`, abre os ancestrais necessários da seção testada e recarrega o
documento entre ensaios para não empilhar wrappers de instrumentação.

Na página real compilada em release, 40 ciclos nativos na seção de Moradia,
fora do topo e com seleção grande, tiveram mediana de 114 ms, percentil 95 de
149 ms e máximo de 226 ms até o marcador de apresentação. O handler teve
mediana de 11 ms e máximo de 22 ms. O marcador acompanha a atualização, mas
não substitui uma medição de todos os pixels da seção. O host não inicializa
todos os serviços da janela principal; não é uma garantia de latência da
instalação completa.

Ctrl com roda passa pelo mesmo zoom da planilha, agrupando eventos por quadro.
Ctrl +/− e Ctrl+0 também são tratados quando o foco está no Flutter. A entrada
nativa do Windows verificou 100% → 110% → 100%, tanto com teclas quanto com roda,
mantendo a largura CSS do documento e a escala de dispositivo. Zoom usa
`saveView`, sem regravar o arquivo financeiro. Anotações em edição são mantidas.

A investigação das células vazias foi somente de leitura: no arquivo local,
as linhas de Moradia estavam vazias na aba 2026 e continham lançamentos na aba
2027. Não foram criados valores nem transferidos lançamentos entre anos para
preencher a tela. O ensaio comparou valores numéricos do motor com o texto dos
nós das duas abas, sem divergências nesse caminho.

## Apresentação nativa e tamanho da captura (1.1.148)

A validação passou a observar pixels da própria seção, sem acrescentar um
marcador de apresentação entre o clique e a mudança observada. A ponte C++
notifica a textura e o widget Dart quando chega um quadro capturado. O widget
invalida somente sua RepaintBoundary e solicita um quadro ao Flutter, sem
reconstruir a página ou manter um temporizador de animação.

O tamanho é enviado após o layout concluído e usa o DPI da View do widget.
Pedidos iguais são ignorados e mudanças no mesmo quadro são agrupadas.
Dimensões fracionárias são preservadas até o arredondamento em pixels físicos.
Superfície, limites do WebView2 e recriação do pool de captura usam as mesmas
dimensões; a recriação não consulta o tamanho antigo do CaptureItem. O callback
de tamanho não depende da assinatura do canal de eventos. A troca de controlador
cancela as assinaturas antigas e envia o tamanho à nova superfície. O descarte
interrompe a captura antes de remover a textura.

O ensaio local com dados sintéticos na página real em um host Debug isolado
confirmou a mudança de pixels em 40/40 cliques, com uma única alternância por
clique: mediana 115,5 ms, percentil 95 por posto 188,9 ms e máximo 311,2 ms.
A mediana dos primeiros dez ciclos foi 152,9 ms e dos últimos dez foi 86,1 ms.
Oito mudanças de tamanho preservaram uma barra de 100 px CSS em 125 pixels
físicos, no monitor com escala de 125%. O teste mede uma amostra de pixels da
seção; não é uma garantia de latência de todos os serviços da instalação.

O modo `--synthetic` cria somente dados em memória. O host aponta o bootstrap
e o arquivo visual para uma pasta temporária própria, usando preferências
simuladas. `LOCALAPPDATA` também deve apontar para uma pasta temporária quando
o ensaio exercitar outros serviços da janela principal. Não use o diretório
de dados da instalação no ensaio. O profiler falha se um clique não
alternar uma vez, os pixels não mudarem ou o tamanho físico não estabilizar.

```text
python test/manual/contas_capture_native_profile.py --pid PID --port PORTA --cycles 40 --synthetic --resize-probe --label verificacao
```

A release Windows usa explicitamente `--target lib/main.dart`. Antes de montar
o MSI, o script `tool/write_windows_release_manifest.ps1` recusa um target de
diagnóstico, compara a versão e os assets empacotados com o fonte e registra
commit, tamanho e SHA-256 dos principais arquivos em `release-build.json`.

Na investigação da diferença entre instalação e compilação local, o MSI
v1.1.147 foi baixado e teve o SHA-256 conferido com o digest da release. Os seis
arquivos comparados (executável, plugin WebView, motor Flutter, `app.so`, HTML e
JavaScript de Contas) eram idênticos aos instalados, e o log MSI registrava a
remoção e nova cópia desses arquivos. Essa comparação não encontrou resíduos
da atualização nesses componentes.

O plugin publicado usa linker 14.52; o plugin reconstruído localmente do mesmo
commit `f40213d` usa linker 14.29. No mesmo host e com o mesmo conjunto sintético,
ambos responderam aos 20 cliques. A captura com a DLL publicada teve mudanças
de tamanho que levaram 2,6 e 4,6 segundos na amostragem; a reconstrução local
ficou entre 0,2 e 0,5 segundo nas oito mudanças. Isso reproduz uma diferença
na estabilização da captura, mas não atribui toda diferença de interação ao
compilador. A validação da correção precisa também do binário produzido no CI.

O host Release corrigido foi compilado pelo GitHub, baixado e conferido pelos
hashes do artefato e de seus arquivos. Usando a cópia em memória da planilha
real, 40/40 cliques alternaram a seção e mudaram os pixels observados: mediana
120,9 ms e máximo 201 ms. Os oito redimensionamentos estabilizaram a largura
física esperada. O pacote de produção do mesmo CI também foi baixado e teve
todos os arquivos do manifesto conferidos. Tanto a DLL quanto o `app.so`
incluíam o novo evento de quadro; a trava de instância única estava presente
no executável de produção e ausente somente no host de diagnóstico.

Controles posteriores com a DLL antiga também responderam rapidamente.
Um ensaio adicional iniciou os módulos da janela principal com dados em
memória, caminhos temporários e sincronização externa desativada. O código
Dart original da WebView da v1.1.147 e a DLL publicada foram executados em
Release, sem depurador do navegador, por 100 alternâncias. A pausa longa
relatada não foi reproduzida nesse cenário. Os atrasos intermitentes vistos
ao redimensionar não demonstram uma causa única para lentidão ao expandir e
recolher. A configuração e os ciclos de foco da instalação ainda não estavam
incluídos nesses controles.

O `ProductVersion` do executável permanece numérico (`1.1.148`), pois o
auxiliar das versões anteriores usa o parser de versões do Windows. O
`FileVersion` conserva `1.1.148+149`, e os campos numéricos e o manifesto
registram a compilação 149. Essa separação evita falha na conferência feita
pelo atualizador já instalado.


### Retorno de foco e pasta compartilhada indisponível (2027-01-01)

A instância Debug rápida foi identificada pelo serviço da VM como o host
`contas_expansion_webview_host.dart`, com preferências em memória e sem
`SharedPreferencesSyncService`. Ela não exercitava os serviços da instalação.

O serviço inferia `isFolder` pela existência do motor já aberto. Quando uma
pasta configurada falhava antes de criar esse motor, `isConnected` continuava
verdadeiro, mas `isFolder` era falso. Receber `resumed` executava o sincronizador
antigo, relendo e serializando o banco na interface antes de constatar que o
caminho não era um arquivo. A configuração tinha modo pasta, baseline antigo
e uma pasta sem manifesto. A reprodução não exigiu criptografia repetida.

O ensaio usou Release com os serviços reais e cópias temporárias das preferências
Windows em disco (cerca de 19 MB), da configuração da pasta e do armazenamento
seguro protegido pelo Windows. Os dados originais permaneceram intactos. O
controle usou o Dart e a DLL WebView publicados na v1.1.147; a variante corrigida
manteve essa DLL e mudou o serviço de sincronização.

Na janela de 1600×900 e DPI de 125%, a ferramenta enviou `WM_ACTIVATE` antes
de cada clique para exercitar a retomada do foco Flutter/WebView. É um cenário
controlado de mensagens do Windows, não uma gravação de ações físicas. Nenhuma
consulta ao Dart/JavaScript precedeu cada clique; o DOM foi lido no final.

| Medição (12 alternâncias) | Original | Serviço corrigido |
| --- | ---: | ---: |
| Mediana entrada → DOM | 743,6 ms | 17,3 ms |
| Maior espera entrada → DOM | 1395,3 ms | 42,4 ms |
| Maior intervalo observado na execução Dart | 1402,5 ms | Nenhum acima de 50 ms |
| Alternâncias registradas no DOM | 12/12 | 12/12 |
| Mudanças de pixels observadas | 2 | 12 |
| Mediana entrada → pixels, com correspondência 1:1 | Indisponível | 97,7 ms |
| Maior espera entrada → pixels, com correspondência 1:1 | Indisponível | 176,6 ms |

No original, o primeiro comando chegou em 29,9 ms, mas os seis recolhimentos
levaram de 1,03 a 1,40 segundo. Os handlers JavaScript tinham mediana de 5 ms.
O controle sem retomadas de foco não reproduzia essa espera. Sem correspondência
1:1 entre entradas e pixels no original, sua latência visual não foi calculada.

A correção conserva o modo configurado após falhas e impede pastas de entrarem
no sincronizador antigo. Também descarta retomadas internas quando a janela
em primeiro plano pertence ao próprio processo. Os testes verificam quatro
retomadas sem releitura indevida e confirmam que voltar de outro aplicativo
ainda sincroniza uma pasta saudável.

O host `test/manual/contas_full_app_profile.dart` e a ferramenta
`test/manual/contas_runtime_independent_profile.py` permitem repetir o cenário
com arquivos temporários. O workflow de diagnóstico compila esse host em
Release no GitHub. Os relatórios não incluem valores financeiros nem credenciais.

O ensaio mais longo confirmou 60/60 alternâncias e mudanças de pixels com o
serviço corrigido e a DLL antiga: mediana visual de 95,5 ms e máximo de 143,5 ms.
Em seguida, o host completo produzido pelo [GitHub Actions](https://github.com/LASEC-UFU/Gestor-UFU/actions/runs/53091154902)
foi baixado, teve commit e hashes conferidos e repetiu a mesma configuração
com a nova DLL e o novo Dart: 60/60 alternâncias e mudanças de pixels, mediana
visual de 95,0 ms, percentil 95 de 112,8 ms e máximo de 189,3 ms. A entrada
chegou ao DOM em mediana de 14,6 ms e máximo de 51,4 ms. Nenhum intervalo Dart
acima de 50 ms foi observado. Essa comparação cobre a compilação do GitHub,
os serviços reais e a sequência repetida, além do controle isolado em Debug.

Uma verificação adicional usou `CONTAS_PROFILE_PHYSICAL=1`, que injeta eventos
de mouse pelo Windows, sem enviar `WM_ACTIVATE` artificialmente. O original
recebeu 23 transições naturais de foco em 12 cliques e voltou a executar o
sincronizador antigo: maior intervalo Dart de 1238,3 ms, 17 alternâncias no
DOM e somente sete mudanças de pixels. As alternâncias extras impedem calcular
uma latência com correspondência 1:1 nesse controle.

Com os binários novos do GitHub, o mesmo modo de entrada confirmou 60 cliques,
60 alternâncias e 60 mudanças de pixels: mediana visual de 131,0 ms, percentil
95 de 149,1 ms e máximo de 185,2 ms. A entrada chegou ao DOM em mediana de
63,4 ms e máximo de 83,3 ms; o maior intervalo Dart observado foi de 52,4 ms.
Esse controle confirma o comportamento com a sequência natural de foco dos
eventos de mouse do Windows, além das mensagens controladas do primeiro ensaio.
