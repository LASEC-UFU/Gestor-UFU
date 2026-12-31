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
- A partir de 120 linhas visíveis, somente a janela próxima ao viewport fica
  montada. Os nós completos continuam em memória, preservando seleção,
  clipboard e formatação. Espaçadores mantêm alturas e a barra de rolagem.
- As alturas reais são medidas; fontes e textos com quebra são respeitados.
  Alterar formatação mede novamente as linhas. Mesclagens verticais conservam
  a tabela completa para preservar a geometria do `rowSpan`.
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
