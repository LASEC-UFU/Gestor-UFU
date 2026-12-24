# Gestor UFU v1.1.112

Contas Pessoais Windows: selecionar o número da linha desenha bordas azuis
em toda a linha. Arrastar pelos números e Shift+clique selecionam intervalos.
Um card recolhido inclui suas linhas internas. Pelo botão direito:
Recortar linha/card, Copiar linha/card e Colar linha/card...; Ctrl+X/C/V na
grade oferecem o mesmo fluxo. Campos de texto conservam sua própria colagem.

A colagem pergunta Substituir destino ou Inserir e deslocar para baixo.
Substituir remove uma linha ou o card recolhido de destino; ajusta o tamanho
do trecho, sem sobrepor silenciosamente outros cards. Recortar só remove a
origem ao concluir a colagem. Uma edição pendente exige Salvar/Não salvar/Cancelar.
Desfazer/refazer restaura os dados e posições. Origem desatualizada, mesclagens
cortadas, seleção parcial de card e destino dentro da origem são recusados.
O clipboard estruturado funciona dentro da mesma aba; mudanças exigem recópia.
Linhas 1–5 podem ser selecionadas, mas ficam protegidas contra transferência.

Cards podem ser filhos de outros cards. A expansão do pai e a do filho são
independentes; o pai recolhido oculta todo o conteúdo. Células, notas, estilos,
mesclagens, regras e fórmulas acompanham a transferência. Fórmulas copiadas
respeitam referências absolutas/relativas. ROWSET é uma representação interna
de conjuntos que ficam descontínuos; não representa compatibilidade com uma
nova função de Excel. Subtotais simples usam os filhos diretos. O Balanço do
Mês em forma aditiva simples elimina a duplicação de um subtotal já incluído
no pai; outras fórmulas personalizadas conservam sua lógica e requerem revisão.

Validação: 32 testes Node, interface de seleção/clipboard/colagem/expansão,
regressões de editor/notas/rolagem e análise Dart. O cenário de mover Rendimentos
UFU para Receita e inserir Descontos em Despesas foi validado com dados sintéticos.
Uma preparação privada somente para 2027 também conservou os 24 pares de
Previsto/Realizado de Balanço do Mês e Balanço Geral, deixando 2026 idêntica.
Essa preparação não é uma gravação nos dados do usuário. Sua aplicação requer
carregar esta versão, pois a anterior não suporta cards aninhados.

Versões Windows e Android 1.1.112+113. Android conserva as funções atuais e
a assinatura de teste existente do pipeline. Nenhum snapshot financeiro privado
é incluído no código-fonte, pacote ou artefatos de testes publicados.
