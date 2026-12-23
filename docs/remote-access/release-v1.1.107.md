# Gestor UFU v1.1.107

Contas Pessoais Windows: Excluir card inteiro na área Painéis e anos e no
menu do botão direito. Selecione uma célula do card; a confirmação mostra
seu nome e a quantidade de contas/linhas. Cancelar mantém tudo intacto.
Confirmar remove suas contas, valores de todos os meses, notas, formatações
próprias e regras de classificação nessa aba. Desfazer restaura o card.

As coordenadas dos outros cards permanecem estáveis. Células removidas ficam
ausentes e suas linhas vazias não aparecem na grade; referências a essas
células passam a contribuir zero para os totais. Os índices removidos não
são reutilizados ao criar outro card, evitando reativar referências antigas.
Uma mesclagem que atravessa o limite do card bloqueia a remoção até ser corrigida.
Pendências não classificadas e dados de outras abas são preservados.

Validação:20 testes Node (16 existentes e4 novos), duas suítes de interface
Edge com dados sintéticos e6 testes de registro do incremento de skills.
Os testes de exclusão também foram incluídos no CI financeiro e na release.
Não foi removido nenhum card ou dado financeiro pessoal do usuário por ferramentas.

Inclui os ajustes anteriores: cabeçalho único nas anotações, endereço centralizado
no hover, troca de célula com Salvar/Não salvar/Cancelar e skills de documentos.
Versões1.1.107+108. O APK conserva a assinatura de teste existente no pipeline.
