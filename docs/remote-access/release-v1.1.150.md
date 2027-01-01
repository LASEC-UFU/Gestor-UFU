## Contas pessoais — aplicar mudanças aos próximos meses

No editor **Valor e anotações**, use **Aplicar mudanças aos próximos meses** depois de editar. O botão também funciona depois de usar Salvar e reabrir a mesma célula durante a sessão.

- Para um valor simples, atualiza as células correspondentes dos meses seguintes na mesma área, Previsto ou Realizado, até dezembro da aba atual.
- Para anotações, identifica as linhas modificadas pela descrição e atualiza apenas os campos alterados. Se uma anotação não existir no destino, ela é inserida; as demais anotações ficam preservadas.
- As fórmulas acompanham os meses de destino, inclusive referências mensais por nome e a opção `.automatico`.
- Antes de gravar, a prévia mostra valores antes/depois e as anotações alteradas, inseridas ou removidas. Cancelar preserva o rascunho e Desfazer reverte a aplicação inteira.
- Descrições duplicadas, fórmulas inválidas ou dados alterados depois da prévia interrompem a operação antes de gravar. Totais manuais de células que já possuem anotações são preservados e identificados na prévia.
- Estilos dos destinos e a aba do próximo ano não são alterados. Novas anotações usam datas válidas no mês de destino e parcelas respeitam seu término.

Validação: testes financeiros de aplicação por área, fórmulas, correspondência de anotações, inserção/remoção, datas, parcelas, conflitos, atomicidade e desfazer; testes de interface para prévia, cancelamento, Salvar/reabrir e preservação do rascunho.

Release estável com MSI para atualização automática no Windows e APK Android. Mantidas as correções de fluidez e os recursos da v1.1.149.
