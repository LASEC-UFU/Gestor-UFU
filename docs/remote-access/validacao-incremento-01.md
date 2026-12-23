# Validação do incremento 01 — 23/12/2026

## Resultado

Implementação inicial na branch `feat/yggstack-multi-machine`. A conexão atual
continua intacta. Não há transporte Yggstack, catálogo, login global ou seletor
novos em produção. Não foi gerado APK/AAB nem feita implantação.

Foi implementada uma primitiva de ciclo de vida de sessões no cliente:
`mobile/lib/core/session/machine_session_manager.dart`. Ela ainda não é usada
por `RemoteHomePage` ou `RemoteApi`. Logo, seus testes não comprovam isolamento
na interface atual ou no servidor.

## Alterações verificáveis

- Identificadores de conta/máquina fazem parte de cada contexto de sessão.
- Operações exigem uma lease obtida antes da operação; leases anteriores são
  inválidas mesmo quando o usuário volta ao mesmo computador.
- Resultado tardio de outro contexto não é entregue como resultado atual.
- Troca recusa mutação ainda em andamento e novas seleções concorrentes.
- Logout invalida conexão ainda em andamento; sessão tardia é encerrada.
- Encerramento falho bloqueia nova conexão e permanece pendente para nova
  tentativa; não se perde a referência da sessão que falhou ao fechar.
- Sem armazenamento de senha/token, repetição ou redirecionamento de operações.
- A autorização real, revogação de servidor, persistência segura e matrícula
  não são implementadas por esta primitiva.

## Evidências

| Verificação | Estado | Evidência/limite |
|---|---|---|
| 11 testes da primitiva | PASS | `flutter test --no-pub session_test.dart` em pacote mínimo temporário, importando o teste original; `+11: All tests passed!` |
| Análise estática dos novos fontes | PASS | `dart analyze mobile/lib/core/session/machine_session_manager.dart tool/export_remote_inventory_test.dart`: `No issues found!` |
| Inventário da instância | PASS | 136 comandos capturados com `list_commands`, schemas e aprovações; nenhuma ação executada |
| Exportador runtime do código | BLOCKED | Hooks nativos do projeto falham antes de carregar o teste; não produziu `inventario-acoes.*` |
| Testes no projeto mobile | BLOCKED | Dart local 3.11.5; mobile exige ^3.12.0. Requisito preservado |
| Testes do projeto desktop | BLOCKED | Hook objective_c falhou por caminho com espaços; tentativa com caminho curto falhou no hook flutter_pty2, exit 64 |
| Build Android/Windows | NOT_RUN | Sem SDK mobile compatível/validação integrada; nenhuma release |
| Rede Wi-Fi externa, 4G/5G, dois hosts e rede institucional | NOT_RUN | Transporte e diretório ainda não implementados; nenhuma autorização institucional presumida |
| Piloto 72h, métricas e paridade das funções | NOT_RUN | Fases futuras |

O pacote mínimo foi criado em
`%TEMP%/gestor-yggstack-session-tests-20261223`, com SDK ^3.11.3 e somente
`flutter_test` em dev_dependencies. Seu `session_test.dart` importa por URI de
arquivo o teste original e chama `suite.main()`. Isso permite testar a lógica
pura sem carregar plugins nativos ou alterar os pubspecs do aplicativo.

O inventário está em `inventario-instancia.md` e `inventario-instancia.json`.
É uma captura da instância em execução, não o resultado do exportador bloqueado.
`list_commands` não informa remoteEnabled; revisar o código antes de expor cada
comando. Não presumir que os 136 comandos são autorizados pelo gateway móvel.

## Decisão necessária (seções 4.2/4.3 do pedido)

O projeto não dispõe de identidade global do Gestor nem diretório remoto por
conta. OAuth atual integra agendas/e-mails; sincronização por pasta não atende
bootstrap de celular novo. A autorização existente não inclui consentimento
para catálogo em Drive/Graph.

Foi perguntado ao operador qual caminho autoriza: Microsoft/OneDrive quando
permitido, Google AppData quando permitido, ou pareamento sem nuvem por QR.
Também foi solicitada a localização da PoC autorizada Go/Kotlin/Pigeon.
Não criar infraestrutura, acrescentar escopos nem prometer descoberta global
antes dessa resposta. Código da PoC não é bloqueio absoluto: pode-se usar o
upstream oficial quando indisponível, com versões e licenças verificadas.

## Continuação

Após escolha: implementar identidade/diretório, transporte userspace, matrícula
segura por host e gateway restrito; conectar a primitiva ao ciclo de vida real da
UI; revisar todas as rotas, inclusive WebSockets e arquivos. O terminal genérico
existente em `/api/v1/powershell` fica fora do novo gateway overlay.

Ainda requerem implementação: revogação persistente offline, sessões com
expiração e prova por dispositivo, concorrência do diretório, integração Go/AAR,
Pigeon, Kotlin, reconexão e interfaces nativas por máquina. Acesso institucional
continua sujeito à autorização e às VPNs exigidas por serviços internos.

Baseline `e3418e0`; referência de rollback `backup/pre-yggstack-20261223`.
Os arquivos deste incremento são novos, sem alteração no fluxo atual do app.
