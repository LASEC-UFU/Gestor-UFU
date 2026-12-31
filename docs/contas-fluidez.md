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
