# Gestor UFU v1.1.118

Inclui os cards Único e Previsto/Realizado da v1.1.117, escolha ao expandir,
conversão pelo menu do cabeçalho e destaque azul/verde da área ativa.

Ajusta a conversão solicitada para Despesas do Mês — 2027: fórmulas zeradas
antigas não fazem aparecer contas no Realizado inicial. As linhas atuais ficam
no Previsto; o Realizado abre exatamente uma linha vazia. Informações antigas
continuam preservadas. A solicitação é aplicada uma vez ao abrir esta versão,
somente na aba autorizada. Se novos valores realizados forem detectados antes
da abertura, a migração avisa e preserva o card em vez de ocultar esses valores.

Validação: 45 testes Node, testes de interface sintéticos e conferência final
numa cópia privada dos dados, com totais e balanços dos 12 meses preservados,
2026 intacto e uma única linha vazia no Realizado. Sem novo teste Android físico.
