# Conexão móvel por Yggstack e múltiplos computadores

Data: 2026-12-23. Estado: incremento inicial; aguardando decisão de identidade/diretório.

## Objetivo e escopo

Substituir a configuração manual para acesso à própria ferramenta por Yggstack
userspace; manter nó móvel único, catálogo privado por conta, matrícula por host,
sessões isoladas e interface móvel para ações autorizadas. Não remover o método
vigente antes de testes reais aprovados. Não transportar LAN, shell ou proxy genérico.

## Evidências do código atual

- Baseline limpo `e3418e0`, branch `feat/yggstack-multi-machine`;
  rollback `backup/pre-yggstack-20261223`.
- Desktop: Flutter/Windows. Cliente: `mobile/`, Flutter/Android.
- `RemoteAccessServer`: TLS, token estático local em secure storage, CIDRs,
  bind IPv4, motor de comandos, tarefas e artefatos locais.
- `mobile/lib/remote_api.dart`: host/porta/token/pin fixos por objeto;
  HTTP e WebSocket usam sockets do sistema, ainda sem Yggstack.
- `mobile/lib/main.dart`: tela monolítica, perfil único, várias requisições
  assíncronas e caches visuais. Troca requer desmontar esse contexto por host.
- `IntegrationService`: OAuth de agenda/e-mail, não login global do Gestor.
- Banco compartilhado: pasta local sincronizada, não API de descoberta para
  instalação móvel nova. Senha da pasta não será identidade de conta.
- PowerShell remoto já existe: será excluído do gateway overlay restrito.
- PoC Go/Kotlin/Pigeon não localizada entre os fontes em `C:\Source Local`;
  localização solicitada. Nenhum segredo de instalação foi lido.

## ADR 001: separar identidade, diretório, transporte e autorização

Yggstack é o transporte determinado. Provedor do catálogo ainda não escolhido.
Não presumir consentimento de Graph/Drive a partir de OAuth de agenda/e-mail ou
do OneDrive instalado. Não adicionar escopos nem infraestrutura antes da escolha
do operador. Se não houver diretório autorizado, usar pareamento inicial, com
limitação explícita de descoberta em celular novo.

O diretório futuro terá registro por machineId, revisão e tombstone. Não terá
tokens do gateway. Registro recebido não concede acesso: matrícula autenticada
determina confiança da chave TLS e autorização local de usuário/dispositivo.

## Incremento independente da decisão

1. Inventário reproduzível dos comandos reais, schemas e permissões, sem executar
   ações. Paridade e callbacks exclusivos de tela permanecem pendentes.
2. `MachineSessionManager`: contexto conta/máquina imutável; lease capturada antes
   da operação; invalidação ao trocar; recusa de resposta atrasada; bloqueio de
   troca durante mutação pendente; fechamento de sessão e sem redirecionamento
   automático nem repetição de operação. Primitiva ainda não conectada à UI.
3. Testes de concorrência e isolamento com sessões sintéticas. Não são testes
   de transporte, autenticação real ou revogação do servidor.

## Próximos incrementos após decisão

1. Configurar um único provedor autorizado e clientes nativos OAuth/PKCE;
   validar identidade imutável entre clientes. Nenhum client secret no APK.
2. Adaptar PoC autorizada ou upstream fixado, secret stores e identidade local.
   Bridge Go/Kotlin/Pigeon tipada para HTTP, WebSocket, anexos e cancelamento.
3. Matrícula por dispositivo, gateway restrito, autorização e revogação por host.
4. Integrar seleção à UI por contexto independente; descartar caches e eventos
   antigos; tarefas aceitas continuam identificadas pelo computador de origem.
5. Testar com contas sintéticas, dois hosts, Android físico, Wi-Fi/4G e autorização
   institucional separada. Medir e registrar PASS/FAIL/BLOCKED, sem presumir CGNAT.

## Critérios e ameaças

Testar conta distinta, host falso, pin adulterado, token de A em B, dispositivo
revogado, logout durante conexão, seleção durante upload/tarefa, registros
concorrentes e host offline. Negar por padrão. Falhas não podem abrir endpoint
público, trocar destino de ação, desativar TLS ou contornar política de rede.

Não há release/APK novo nem ativação do overlay neste incremento. Licenças,
SBOM, versões Go/Yggstack/Pigeon e builds nativos ainda precisam ser fixados e
validados após acesso à PoC ou escolha explícita de upstream.
