## Contas pessoais — reatividade por célula e correção do bloqueio periódico

- Células usam estado computado com dependências dinâmicas de fórmulas e formatação condicional. Editar uma conta invalida somente a origem e seus dependentes; se o resultado intermediário não muda, os cálculos seguintes são reutilizados.
- A apresentação compara texto, estilo e anotação por célula. Nós fora da tela são atualizados quando materializados; a tabela e as células não relacionadas são preservadas.
- Expandir/recolher altera a visibilidade e os controles da seção, sem chamar a reconstrução geral da grade nem invalidar os cálculos.
- O padrão de apresentação por célula foi adaptado dos notificadores da tabela HART do projeto `process_simul`, mantendo o editor compartilhado com a consulta Android.
- Corrigido um bloqueio externo ao renderer: a sincronização da pasta compartilhada serializava e calculava checksums de todos os módulos a cada três segundos na thread da interface. Agora reutiliza snapshots de grupos inalterados e processa grupos grandes em um isolate.
- Formato dos snapshots, SHA-256, criptografia e regras de sincronização/conflitos permanecem compatíveis.

Diagnóstico nativo no Windows: a carga periódica anterior ocupou a thread da interface por 1.065–1.452 ms e um clique nesse intervalo levou cerca de 910 ms para aparecer. Com a correção e o estado reativo, 40 ciclos no host debug isolado tiveram apresentação confirmada: mediana de 101 ms, percentil 95 de 129 ms e máximo de 135 ms. Rodadas posteriores sem alterações ficaram em 0–3 ms. Esses tempos são deste equipamento e do host de diagnóstico, não uma garantia para qualquer instalação.

Validação local: 94 testes JavaScript, 34 testes Flutter e 14 verificações de interface. Inclui cálculos incrementais comparados a uma avaliação limpa, fórmulas entre abas, ciclos/erros, estilos condicionais, rascunhos, mesclagens, copiar/colar, rolagem, snapshots e sincronização entre computadores. O diagnóstico leu os dados financeiros apenas em memória; seus relatórios não fazem parte da release.

Referência da apresentação por célula: [HartTableNotifier do process_simul](https://github.com/josuemoraisgh/process_simul/blob/main/lib/application/notifiers/hart_table_notifier.dart).
