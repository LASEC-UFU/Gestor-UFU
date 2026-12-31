## Contas pessoais — salvamento de visualização e alinhamento

- Expandir/recolher e trocar a área de um card salvam somente o estado visual, sem enviar a pasta financeira inteira pela ponte do Windows.
- O estado visual usa um arquivo local pequeno e escrita assíncrona, evitando a regravação síncrona das preferências financeiras a cada clique.
- A restauração confere os cabeçalhos e mantém valores, fórmulas, estilos e anotações intactos. Alterações de dados continuam usando o armazenamento existente.
- Botões esquerda/centro/direita acessíveis na barra de ações e no inspetor para alinhar o valor ou texto da célula.
- Prévias e campos de anotações permanecem alinhados à esquerda, inclusive em células alinhadas à direita ou ao centro.
- Versão e número da compilação aparecem no rodapé para identificar o aplicativo aberto.

Validação local: 88 testes JavaScript, 18 testes Flutter, 13 verificações de interface e análise estática sem problemas. Os testes incluem 13 ciclos reais de expandir/recolher com espera pelo salvamento, gravações sucessivas do arquivo separado, restauração, rascunhos, mesclagens, alinhamento e consulta sem escrita.

No teste sintético com quatro abas anuais e anotações extensas, cada mensagem de visualização passou de cerca de 19 MB para aproximadamente 100 bytes. A serialização medida em Edge headless caiu de 110–177 ms para 0–0,2 ms. A medição inclui o salvamento posterior ao clique, ausente da comparação anterior; não equivale a uma medição física de quadros no aplicativo Windows.
