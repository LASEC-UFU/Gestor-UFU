## Contas pessoais — expansão e recolhimento mais rápidos

- Abrir e recolher uma seção reutiliza a tabela, os cabeçalhos e os índices existentes.
- As linhas são criadas conforme entram na área visível, reduzindo o trabalho na primeira abertura.
- Selecionar, copiar ou formatar intervalos grandes não cria todas as linhas da planilha.
- A navegação pelas setas e o posicionamento das anotações dispensam varreduras repetidas das mesclagens.
- A formatação mede as alturas necessárias sem remontar toda a planilha.
- Rascunhos, subseções, áreas Previsto/Realizado, linhas congeladas e mesclagens continuam preservados.

Validação local: 88 testes JavaScript e 12 verificações de interface, incluindo expansão, modos, arraste/desfazer, copiar/colar, rolagem vertical, Alt com rolagem horizontal e consulta mensal no Android. O novo teste funcional de expansão também integra o CI.

Em Edge headless, com 600 contas sintéticas e 12 meses, a mediana da expansão seguinte caiu de 92 para 8 ms, e a do recolhimento de 19 para 6 ms. A primeira abertura caiu de 1.121 para 112 ms. Os tempos variam conforme o arquivo e o equipamento e não substituem uma medição física no aplicativo Windows.

A atualização preserva os dados pessoais e o formato de armazenamento.
