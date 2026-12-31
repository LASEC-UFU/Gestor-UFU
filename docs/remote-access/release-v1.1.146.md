## Contas pessoais — redução de trabalho repetido

- Ícones, contagens, ações e controles dos cards duplos são preservados ao abrir/recolher. O estado muda sem recriar esses elementos ou contar novamente suas linhas.
- Espaçadores são reaproveitados mesmo quando o recolhimento interrompe a janela virtual.
- Alturas já medidas são reutilizadas; alterações de texto, fonte, modo de edição e tamanho da janela invalidam as medidas necessárias.
- Um cache limitado de visibilidade evita repetir varreduras dos mesmos estados. Pedidos para mostrar a área já aberta não atualizam a grade nem agendam salvamento.
- Expandir/recolher interrompe a inércia de rolagem pendente, evitando movimentação para posições do layout anterior.
- O caminho de armazenamento visual é resolvido uma vez por instância. Estados idênticos não são gravados novamente e eventos repetidos do mesmo cursor não reconstroem o WebView.

O teste após carregar as linhas verifica 120 ciclos e mais 40 ciclos atravessando o limite da janela virtual: zero recálculos de fórmulas, criação de elementos, leituras de geometria e novas contagens/varreduras no trecho repetido. Memória de linhas e caches permanece limitada/estável nesse ensaio.

Validação local: 94 testes JavaScript, 35 testes Flutter e 15 verificações de interface, incluindo rascunhos, mesclagens, formatação, copiar/colar, rolagem vertical e Alt com rolagem horizontal.

Na medição nativa de 100 ciclos em host debug isolado, com sincronização e resolução nativa do caminho de armazenamento, todos tiveram apresentação confirmada. Mediana: 102 ms; percentil 95: 124 ms; máximo: 235 ms. A mediana dos primeiros 20 ciclos foi 104 ms e dos últimos 20 foi 100 ms. Não houve degradação progressiva nesse ensaio; os tempos não são garantidos para outros equipamentos nem representam todos os serviços da janela principal.
