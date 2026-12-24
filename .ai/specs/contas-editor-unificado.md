# Editor único de células — Contas Pessoais

Clique simples seleciona; duplo clique e F2 abrem o painel inline. Não restaurar
o antigo valueDialog. A barra de fórmulas é editável quando há no máximo uma
linha de anotação, sem editor ou seleção de linha inteira ativos. Enter/Tab
salvam e Esc cancela o rascunho da barra. No painel, Esc e Fechar compartilham
Salvar/Não salvar/Cancelar. Setas apenas selecionam, fechando o painel anterior
após tratar o rascunho. Troca de aba e busca também resolvem alterações pendentes.
Um único item não exibe indicador/prévia rápida, mas permanece nos dados.
Editar seu valor pela barra preserva descrição, parcelas e metadados.

O editor preserva notas livres e metadados existentes. Notas estruturadas
aceitam quantia ou fórmula no primeiro campo, sem execução de JavaScript.
Book.applyAnnotatedValue valida o resultado antes de conservar a mutação;
erros restauram integralmente a célula. Campos manuais divergentes do
detalhamento são apresentados explicitamente. Edição apenas de metadados
não substitui a fórmula ou o valor existente.

O saldo da célula é soma em centavos ou fórmula agregada ROUND dos itens.
Realizado nunca projeta parcelas. Notas e fórmulas mantêm compatibilidade
com o JSON existente. Projeção de fórmula prevista usa snapshot numérico.

Verificação: contas_note_formulas_test.cjs, contas_unified_editor_ui_check.py,
contas_notes_ui_check.py, contas_ui_check.py e regressão do motor. Fixtures
sintéticas, sem documentos reais ou credenciais. Matriz TSV não é inserida
diretamente na grade; campos individuais aceitam colagem.

A ponte Windows usa o tempo de duplo clique do sistema e mant?m a c?lula do primeiro
clique quando fechar um painel muda a posi??o das linhas. Foco interno do WebView
n?o equivale a sair do aplicativo. O plugin local atualiza o cursor antes de
down/up. Testes devem incluir cliques de350/430ms, painel acima, zoom e aus?ncia de hover.
