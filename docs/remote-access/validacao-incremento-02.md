# Incremento 02 — QR sem nuvem e Yggstack

Data: 23/12/2026. Branch: `feat/yggstack-multi-machine`.
Baseline de recuperação: `backup/pre-yggstack-20261223`.

## Resultado e alcance

Implementados matrícula local por QR, catálogo local sem credenciais embutidas,
cofre individual por host, seletor com isolamento de sessão e nó userspace
Go/Yggstack integrado por Kotlin/Pigeon. Não há nuvem, descoberta global ou
serviço de VPN próprio. Cada computador exige um pareamento físico inicial.

Conforme pedido, novos vínculos têm **Vínculo sem expiração automática** marcado
por padrão. A credencial é individual por celular e computador e continua
revogável. Desmarcar limita novos vínculos a 30 dias. O convite QR permanece
limitado a um uso e cinco minutos. Metadados sozinhos não concedem sessão.

O gateway aceita somente destino local fixo. O novo modo exclui PowerShell,
agente genérico e automação Web genérica; não representa paridade completa.
O método anterior permanece disponível em configuração avançada.

## Verificações automatizadas

| Verificação | Resultado | Escopo |
|---|---|---|
| Autoridade de matrícula | PASS, 15 testes | Convite, revogação, persistência, credencial permanente após dez anos simulados, mesmo celular em A/B sem aceitar token cruzado |
| Flutter móvel | PASS, 21 testes | 11 de sessões, 7 de catálogo/perfil, 3 da bridge |
| Backend/registro e inventário | PASS, 7 testes | Registro real e exportador sem executar operações de negócio |
| Go | PASS, 3 testes | Dois nós locais reais userspace, HTTPS, WSS, pin incorreto negado, redirecionamentos bloqueados |
| Windows release | PASS | Flutter 3.41.9, agente Go incluído no bundle |
| Android debug | PASS | Flutter 3.44.0, Kotlin/Pigeon e AAR para três ABIs |

Total: 46 testes distintos aprovados; execuções repetidas não são somadas.
Inventário contém 136 IDs de comandos, iguais aos IDs capturados na instância.
Não significa que todos os comandos foram executados no celular.

## Dependências e reprodução

Go 1.26.3; Yggstack `c3b94bcf0303`; yggdrasil-go 0.5.16; Pigeon 29.1.0;
JDK 17.0.14; NDK local 28.2.13676358. Demais versões nos lockfiles.
Bindings gerados são versionados; AAR e executáveis são produtos de build.

O Android usa `-ldflags=-checklinkname=0`, compatibilidade documentada pelo
[mantenedor do anet](https://github.com/wlynxg/anet#how-to-build-with-go-1230-or-later)
para a dependência de rede em Go moderno. Não modifica validação TLS.
O Windows usa patch vendorizado de native_toolchain_c 0.19.2 para executar
compiladores `.exe` diretamente quando os caminhos contêm espaços. Logs desse
patch omitem valores de ambiente. SDK Windows permanece na versão do projeto.

SBOM descritivo de 22 módulos nativos e textos de licença estão em
`native/yggtransport`; avisos seguem nos assets dos dois aplicativos. Licenças
Yggstack/Yggdrasil preservam LGPL e exceções fornecidas upstream. A coleta não
substitui revisão jurídica da distribuição nem garante termos dos peers.

## Piloto físico e pendências

Galaxy S23 Ultra SM-S918B reconhecido e autorizado via ADB. Atualização do app
1.1.72 inicialmente recusada pelo Android: `INSTALL_FAILED_UPDATE_INCOMPATIBLE`
(assinaturas diferentes). Variante `.qrpilot`, identificada como **Gestor UFU
Remoto — Teste QR**, instalada com sucesso. Depois, a versão antiga foi removida
com autorização explícita do usuário, incluindo seus dados locais. Não foram
lidas credenciais. A variante é ativada somente no debug com
`GESTOR_REMOTE_PILOT=1`. A atividade abriu com `Status: ok` e processo presente;
a tela **Meus computadores** foi confirmada pelo usuário e pela árvore de
acessibilidade do próprio pacote após desbloqueio. Scanner e conexão ainda não
testados. A versão Windows instalada permanece anterior: é necessário fechá-la
e abrir o bundle de teste antes de gerar o QR.

APK piloto: `mobile/build/app/outputs/flutter-apk/app-debug.apk`, versão 1.1.99,
code 100. SHA256:
`53B4A29A5EDEE46DB97E66D6DBB6051DFAF436C52DCA1FE529D0B93773232777`.
Pacote Windows de desenvolvimento:
`build/GestorUFU-QR-sem-nuvem-teste-windows.zip` (26.604.798 bytes).
O aplicativo Windows instalado não foi substituído ou reiniciado.

NOT_RUN: dois computadores físicos em redes distintas, Wi-Fi externo/4G/5G,
rede institucional autorizada, alternância de rede, reinício com cofre real,
revogação ponta a ponta, piloto de 72 horas e métricas de desempenho/bateria.
Testes de dois nós locais não demonstram travessia de NAT/CGNAT ou disponibilidade
de peers comunitários. Não houve alteração de firewall ou roteador.

Pendentes: replicação direta do catálogo, streaming de arquivos com progresso e
cancelamento (bridge ainda usa buffer de até 100 MB), diagnóstico/reconexão mais
detalhados, recuperação guiada de troca de certificado e paridade das funções
genéricas excluídas. Troca inesperada de certificado é bloqueada.

Não declarar o projeto integralmente concluído antes do piloto e dessas entregas.

## Incidente de pareamento no piloto

O operador relatou duas recusas HTTP e confirmou que o diálogo QR permaneceu
aberto. A compilação Windows nova foi confirmada em execução. Causa ainda
indeterminada: o cliente anterior escondia o status HTTP e o servidor agrupava
falhas de convite e armazenamento em uma única resposta 403.

Correção de diagnóstico: respostas específicas para convite inválido (403),
dados inválidos (400), limite (429) e falha ao persistir vínculo (503). O cliente
mostra status e somente códigos conhecidos, sem reproduzir corpo de erro,
convites ou tokens. Três testes adicionais passaram, incluindo servidor antigo,
JSON inválido e omissão de conteúdo sensível. APK atualizado e instalado via
ADB com sucesso. Reteste de pareamento ainda pendente; não afirmar correção da
causa original apenas pela melhoria do diagnóstico.

Reteste físico posterior: operador informou sucesso; a árvore de acessibilidade
do pacote Android confirmou **Computador conectado**, **Máquina ativa: Meu
computador**, **Trocar computador** e carregamento do módulo selecionado. Nenhuma
operação de negócio foi executada pelo agente. Processo Yggstack Windows estava
ativo. Isso comprova matrícula/sessão e consulta da interface no ambiente atual;
não comprova sozinho que a rota utilizada era exclusivamente overlay ou rede
móvel. Causa das recusas anteriores permanece não determinada.

Bundle separado com diagnóstico do servidor pronto em
`build/qrdiagnostic/Release/GestorUFU.exe`, gerado com mesmo runner/engine e
plugins Windows mais novo AOT/assets via Flutter assemble. Não substituiu a
instância em execução e não foi iniciado, pois o reteste já conectou.
