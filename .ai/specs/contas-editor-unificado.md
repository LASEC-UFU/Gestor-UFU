# Editor único de células — Contas Pessoais

Entrada manual por seleção de célula e painel inline. Não restaurar o antigo
valueDialog nem gravação direta pela barra de fórmulas. F2/duplo clique focam
os campos; Esc e Fechar compartilham o tratamento de rascunho. Setas na grade
acompanham células visíveis e pulam os limites de mesclagens. Troca de aba e
busca também resolvem alterações pendentes.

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
