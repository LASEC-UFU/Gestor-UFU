# Matriz de validação da recuperação web

Testes usam dados fictícios. O navegador e o servidor HTTP são reais; o
transporte do modelo é controlado para comprovar chamadas, limites e conteúdo.

| # | Cenário solicitado | Evidência automatizada |
|---|---|---|
| 1 | ID alterado | `web_recovery_browser_test`: ID/texto alterados, ação e pós-condição |
| 2 | CSS alterado | `changed CSS class` |
| 3 | Texto do botão alterado | Cadastrar → Salvar cadastro, uma única requisição POST |
| 4 | Rótulo alterado | `changed input label and ID`, preserva o valor fornecido |
| 5 | Componente atrasado | `delayed component`, sem chamada à IA |
| 6 | Modal | `expected button inside modal`, pós-condição preservada |
| 7 | Navegação intermediária | Redirecionamento e iframe com outro nome, pós-condição no quadro certo |
| 8 | Conexão temporária | `temporary connection failure`, só leitura repetida |
| 9 | Sessão expirada | Fixture de autenticação e `pwdSenha` text, sem IA/credencial |
| 10 | Interrupção | Marcador persistido antes do envio, reload e retomada |
| 11 | Sem duplicidade | Timeout com confirmação não repete; falta de prova mantém revisão; POST contado |
| 12 | Agente automático | Executor chama o contrato de IA e entrega a skill, sem comando manual |
| 13 | Correção persistida | Novo serviço carrega a localização corrigida do banco |
| 14 | Reutilização futura | Segunda execução não chama a IA |
| 15 | Outro processo | Mesma intenção/contexto reutiliza a base geral |
| 16 | Loops | Abstinência, índices inválidos, proposta repetida e orçamento global de chamadas |
| 17 | Credenciais/dados sensíveis | Contexto anonimizado; senha text ausente da observação; captura omitida |
| 18 | Intervenção excepcional | Recuperável segue sozinho; autenticação/resultado incerto pedem revisão |
| 19 | Reversão | Restaura localização, revoga regra e recusa sobrescrever edição posterior |
| 20 | Compatibilidade | Serialização antiga, testes anteriores de processos, navegador e interface |

Há ainda testes para cancelamento durante o diagnóstico (sem proposta tardia),
revogação de um aprendizado que passou a falhar, controle incompatível,
origem diferente, privacidade do contexto e pós-condição que aparece em outro
iframe (não pode confirmar falsamente).

## Reprodução

No Windows, com Edge/Chrome e o Flutter do projeto:

```powershell
./tool/check_web_recovery.ps1 -ReportPath "$env:TEMP/web-recovery-tests.txt"
flutter test test/modules/web_process_page_test.dart
dart analyze lib/modules/inserir_documentos_sei lib/data/services/ai_agent/agent_text_service.dart lib/platform/contracts/ai_text.dart
```

O script cria um pacote temporário com as mesmas fontes e fixtures, executa
serialmente os testes e remove somente essa pasta após validar o caminho.
Evita depender de hooks nativos de outros módulos para testar o navegador.
A integração exige navegador instalado: sua ausência faz o teste falhar.
O workflow `Web recovery integration` executa essa verificação no GitHub.

## Ambiente desta implementação

O checkout e o SDK locais contêm espaços no caminho. O hook de compilação
de `flutter_pty2`/`native_toolchain_c` não conseguiu invocar o compilador nesse
ambiente. A validação da interface completa foi realizada com uma cópia das
mesmas fontes em caminho sem espaços e ajuste temporário da invocação do
compilador no cache local; o arquivo original do cache foi restaurado depois.
Esse contorno não altera o código entregue, a árvore de dependências nem o
comportamento do aplicativo. A suíte de navegador também roda pelo script
reproduzível, sem essa dependência nativa alheia ao módulo.

O teste de reconexão foi estabilizado para abrir `about:blank`, navegar uma
única vez na primeira conexão e drenar stdout/stderr do processo de teste.
Mantém a reconexão real ao navegador já aberto e a conferência das capturas.

## Resultados locais

- 105 testes de executor, aprendizado e navegador: passaram.
- 78 testes de executor e interface no checkout completo: passaram (há
  sobreposição com a suíte anterior).
- 9 testes de transporte textual e cancelamento de login dos CLIs: passaram.
- Total de cenários de teste distintos nessas suítes: 120.
- Análise estática dos arquivos alterados: sem problemas.

Além dessas rodadas, a publicação é condicionada ao resultado do workflow
`Web recovery integration` no commit efetivamente enviado ao GitHub. O título,
tag, commit e links da publicação são informados no relatório de entrega.
