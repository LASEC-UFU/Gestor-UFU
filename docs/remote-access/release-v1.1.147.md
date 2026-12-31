## Contas pessoais — recolhimento e zoom

- Corrigido trabalho repetido na soma da seleção ao expandir/recolher. Seleções grandes reutilizam um índice das mesclagens e resultados válidos, mantendo a invalidação após edição, mudança de área ou visibilidade.
- Recolhimento calcula o destino da janela virtual antes de montar suas linhas, evitando uma segunda montagem causada pela posição antiga de rolagem.
- Corrigida invalidação do layout de linhas ocultas quando muda a área de um card duplo.
- Ctrl + roda amplia/reduz; Ctrl + “+”/“−” e Ctrl+0 funcionam tanto na planilha quanto com foco na interface nativa. Alt + roda mantém a rolagem horizontal.
- Zoom é salvo como preferência visual local e não regrava os dados financeiros a cada passo.

Validação: testes de regras financeiras, reatividade, seleção grande, visibilidade de valores, rascunhos, mesclagens, alinhamentos e rolagem. Diagnóstico ampliado para executar a página real em release e enviar entrada nativa do Windows; o host de teste mantém as gravações isoladas dos dados financeiros.

Na instalação, o rodapé de Contas pessoais identifica esta versão como **v1.1.147 (148)**.
