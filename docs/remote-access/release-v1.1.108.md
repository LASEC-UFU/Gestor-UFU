# Gestor UFU v1.1.108

Contas Pessoais no Windows usa um único editor de valores e anotações abaixo
da célula selecionada. O diálogo antigo de valor foi removido. Clicar ou navegar
com as setas na grade abre o painel da nova célula, inclusive quando vazia.
Esc e Fechar usam Salvar/Não salvar/Cancelar se houver alterações. As setas
dentro de um campo continuam movendo o cursor do texto.

O campo Valor aceita quantias ou fórmulas iniciadas por =, com o motor existente
(referências, aritmética, SUM, SUMIF, ABS, ROUND, MIN e MAX). Itens com fórmulas
mantêm dependências vivas. Fórmula inválida ou circular bloqueia a gravação.
Alterar somente descrições preserva o cálculo existente. Valores ou fórmulas
manuais que não correspondem ao detalhamento ficam explícitos no painel;
editar os valores dos itens passa a calcular a célula pelos itens.

Copiar mês anterior e Valor novo preparam o mesmo painel, sem gravar antes de
Salvar. A barra de fórmulas passa a ser de consulta. Colar um valor na grade
prepara o editor; colagem de matriz TSV não grava diretamente várias células.
O painel fica dentro da largura visível e acompanha a rolagem horizontal.
Rascunhos também são tratados antes de trocar a aba ou buscar outra célula.
Realizado não projeta parcelas. Projeção prevista de item com fórmula usa o
valor calculado atual como quantia das parcelas seguintes.

Validação local: 26 testes Node, três suítes de interface Edge com dados
sintéticos, análise Dart sem problemas e seis testes de registro de módulos.
Inclui testes de desfazer/refazer, copiar, notas livres, cálculos circulares,
preservação de fórmulas, Esc, troca com rascunho, células mescladas e ocultas.
Nenhum documento ou dado financeiro pessoal foi modificado pelos testes.

Windows e Android: 1.1.108+109. O APK mantém as funções móveis existentes;
o módulo financeiro Android ainda não está concluído. O pipeline mantém a
assinatura de teste Android existente. Instalação sobre APK de outra chave
pode exigir procedimento de migração; não apagar dados sem backup.
