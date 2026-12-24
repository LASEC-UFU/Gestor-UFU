# Gestor UFU v1.1.119

Contas Pessoais:

- Soma de valores selecionados no canto direito da mesma linha das abas anuais.
- Ctrl+C/X/V para células/intervalos, incluindo fórmulas, notas, estilos e
  mesclagens completas; recorte só remove a origem depois da colagem válida.
- Colagem entre áreas e abas da mesma pasta, com desfazer/refazer e proteção
  de destino alterado enquanto a leitura do clipboard está pendente.
- O + oferece menu compacto Previsto/Realizado, junto ao botão. Clique fora
  ou Esc fecha, sem diálogo grande nem botão Cancelar.
- As duas colunas mensais da área aberta aceitam texto, valor e fórmula.
  Pode-se usar descrição/quantia ou Mesclar células. Desmesclar desfaz o grupo.
  Conteúdos adicionais exigem confirmação antes de serem descartados.
- Clicar no total da outra área, no cabeçalho expandido, troca a lista. A área
  ativa fica cinza; o clipboard é preservado nessa troca.

Processos do agente/terminal passam UTF-8 ao Python. PowerShell inicializa saída
e leitura de arquivos UTF-8, e o prompt orienta a codificação de novos processos.
Resultados antigos que já perderam caracteres não são adivinhados ou reescritos.

Validação: 57 testes Node; integração sintética de interface incluindo clipboard
nativo simulado e resposta atrasada, cópia entre áreas, dropdown, duas colunas e
mesclagem. Regressões de notas, duplo clique, linhas/cards e alinhamento passaram.
Python e PowerShell reais preservaram acentos em teste Flutter. Análise estática
sem problemas. Não foram alterados lançamentos financeiros reais nesta entrega.
