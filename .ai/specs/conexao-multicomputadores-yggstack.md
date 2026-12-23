# Conexão móvel por Yggstack e múltiplos computadores

Data: 2026-12-23. Estado: QR sem nuvem autorizado; integração e validação em andamento.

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

Yggstack é o transporte determinado. O operador escolheu QR sem nuvem.
Não presumir consentimento de Graph/Drive a partir de OAuth de agenda/e-mail ou
do OneDrive instalado. Não serão adicionados escopos nem infraestrutura externa.
O catálogo fica no cofre do celular e cada computador exige pareamento inicial.
Um celular novo precisa ler os QRs novamente; máquinas novas não são descobertas
sem um novo pareamento. Vínculos por dispositivo podem ser sem expiração por
escolha explícita do operador; convites continuam expirando em cinco minutos.

O catálogo é local ao celular e protegido pelo cofre, separado das credenciais
individuais por máquina, também guardadas no cofre. A autoridade dos vínculos
fica no computador: somente digests dos tokens são persistidos ali. O pin TLS
chega pelo QR físico, junto do convite efêmero; o catálogo por si só não concede
acesso. Não há arquivo global sobrescrito por computadores concorrentes.

## Incrementos implementados

1. Inventário reproduzível dos comandos reais, schemas e permissões, sem executar
   ações. Paridade e callbacks exclusivos de tela permanecem pendentes.
2. `MachineSessionManager`: contexto conta/máquina imutável; lease capturada antes
   da operação; invalidação ao trocar; recusa de resposta atrasada; bloqueio de
   troca durante mutação pendente; fechamento de sessão e sem redirecionamento
   automático nem repetição de operação. O seletor usa o gerenciador e monta
   uma instância independente da tela existente para cada máquina ativa.
3. Matrícula QR de uso único, convite de cinco minutos, token por dispositivo e
   host, opção sem expiração, revogação persistida e catálogo local no cofre.
4. Nó Go/Yggstack fixado, ponte Kotlin/Pigeon para HTTP/WebSocket e listener
   específico no computador, sem TUN ou SOCKS. Gateway recusa shell, agente
   genérico e automação Web genérica.
5. Testes sintéticos de sessões, matrícula, armazenamento e bridge; teste real
   local de dois nós userspace com TLS e WebSocket. Não comprovam redes externas.

## Pendências de aceitação

1. Validar instalação física. Builds Windows release e Android debug passaram;
   o hook Windows recebeu correção vendorizada e reproduzível.
2. Testar scanner, cofres, revogação e troca de máquina no Android físico.
3. Implementar replicação direta opcional do catálogo, sem distribuir tokens de
   um host para outro nem prometer descoberta inicial sem QR.
4. Streaming de anexos, diagnósticos mais específicos e alternativas restritas
   para funcionalidades genéricas excluídas antes de afirmar paridade total.
5. Testar com identidades sintéticas, dois hosts, Android físico, Wi-Fi/4G e autorização
   institucional separada. Medir e registrar PASS/FAIL/BLOCKED, sem presumir CGNAT.

## Critérios e ameaças

Testar conta distinta, host falso, pin adulterado, token de A em B, dispositivo
revogado, logout durante conexão, seleção durante upload/tarefa, registros
concorrentes e host offline. Negar por padrão. Falhas não podem abrir endpoint
público, trocar destino de ação, desativar TLS ou contornar política de rede.

Não há ativação da nova conexão no app instalado. Versões estão fixadas nos
lockfiles e go.mod/go.sum. Avisos de 22 módulos nativos estão coletados e
incluídos nos assets; o inventário não substitui revisão de distribuição.
Consultar `docs/remote-access/guia-qr-sem-nuvem.md` e o relatório de validação.
