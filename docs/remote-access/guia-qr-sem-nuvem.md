# Acesso por QR Code, sem nuvem

Implementação em desenvolvimento na branch `feat/yggstack-multi-machine`.
As instruções abaixo são para a compilação nova, ainda sujeita aos testes de
instalação e rede. O aplicativo instalado não é atualizado ao editar o código.

## Em cada computador

No painel, clique em **Acesso móvel** para abrir **Acesso remoto pelo Android**:

1. Preencha **Nome amigável deste computador**, por exemplo “Casa”.
2. Confirme **Esta rede autoriza o transporte Yggdrasil** somente em rede
   autorizada. Na instituição, a autorização depende da TI.
3. Clique em **Permitir acesso remoto privado a este computador**. O certificado
   local é gerado automaticamente quando ainda não existe. A identidade do nó
   e da máquina permanece no cofre local; nenhum IP ou peer é digitado pelo
   usuário comum. Não é necessário alterar o roteador ou instalar outra VPN.
4. Escolha **Vínculo sem expiração automática**, marcado por padrão conforme
   pedido do operador. Desmarcar limita os novos vínculos a 30 dias.
5. Clique em **Parear celular por QR Code** e leia o QR na tela física desse
   computador. O convite permite um uso e expira em cinco minutos. Fechar o
   diálogo invalida um convite ainda não utilizado.

Repita em cada computador. O programa deve permanecer aberto; desligamento,
suspensão ou perda de rota tornam a máquina indisponível. A opção persiste para
iniciar junto do Gestor, não instala um serviço do Windows nem liga a máquina.

Se usar a conexão anterior, o QR também simplifica o pareamento na rede já
autorizada, mas isso não transforma essa modalidade em conexão Yggstack.

## No celular

1. Em **Meus computadores**, marque **Manter conectado** se quiser guardar a
   credencial no cofre do Android. A senha do usuário não é armazenada.
2. Toque em **Adicionar computador por QR Code**, permita a câmera, leia o QR
   da tela do computador e confirme o nome em **Vincular**.
3. Toque no computador cadastrado para conectar. **Atualizar disponibilidade**
   verifica os computadores conhecidos, sem varrer a rede.
4. O cabeçalho identifica o computador ativo. Use **Trocar computador** para voltar
   à lista. Envios ainda em andamento impedem a troca; tarefas já aceitas
   continuam no computador de origem e podem ser acompanhadas ao retornar.

O nó móvel é reutilizado entre máquinas; credenciais, conexões e telas pertencem
à máquina selecionada. Uma resposta atrasada não muda o destino de uma ação.

## Token sem expiração e revogação

“Sem expiração” aplica-se à credencial individual emitida após o pareamento.
Ela continua vinculada ao computador e ao celular autorizados e exige a
identidade TLS cadastrada. Não amplia permissões nem torna o QR permanente.

No computador: **Dispositivos autorizados → Revogar**. A revogação é salva no
cofre local e fecha as assinaturas de eventos dos celulares pareados. Uma
credencial revogada não volta a funcionar após reiniciar o Gestor.

No celular: **Desvincular computador → Revogar e remover**. A operação precisa
alcançar o computador; em falha, o cadastro é mantido e a tela informa que a
revogação não foi confirmada. Também é possível revogar diretamente na tela do
computador, inclusive quando o celular está sem conexão.

Sem **Manter conectado**, o catálogo preserva os dados de identificação, mas
não persiste a credencial daquele vínculo. Após reiniciar o aplicativo será
necessário novo QR. Isso não equivale a revogar uma credencial no computador.

## Limites desta modalidade

- Não há login global nem catálogo em Drive/OneDrive. Um celular recém-instalado
  precisa ler os QRs novamente; uma nova máquina não aparece automaticamente.
- A versão inicial mantém o catálogo no celular; replicação direta entre
  dispositivos previamente autorizados ainda não está implementada.
- Na compilação de revisão Android, **Agente → Conversas** lista o histórico do
  computador ativo. Selecione a conversa para continuar, ou use **Nova conversa**.
  Atualize também o Gestor Windows para esse recurso. O agente remoto opera em
  **Só o Gestor** e mantém as confirmações dos módulos. PowerShell, acesso genérico
  a arquivos/shell e automação Web genérica continuam excluídos. Não há paridade
  total de funcionalidades comprovada.
- Anexos mantêm o limite atual de 100 MB e ainda atravessam a bridge em buffer.
  Streaming com progresso/cancelamento de arquivo ainda exige outro incremento.
- Peers comunitários e redes reais podem estar indisponíveis ou bloquear o
  protocolo. Não há fallback para endpoint público, proxy da LAN ou alteração de
  firewall para contornar políticas. VPNs exigidas por outros serviços continuam
  necessárias.
- Testes locais não substituem testes em Android físico, Wi-Fi externo, 4G/5G,
  dois computadores reais ou rede institucional autorizada.

## Compilar e recuperar

O módulo Go está em `native/yggtransport`; Go e dependências têm versões fixadas
em `go.mod`/`go.sum`. Os scripts de build geram o agente Windows e o AAR Android;
o CI inclui o componente antes de empacotar. Não há chaves de produção no código.

Windows: `powershell -File tool/build_private_transport.ps1 -Target windows` e
o build Flutter habitual. Android: configure Android SDK/NDK e execute o mesmo
script com `-Target android`, seguido de `flutter build apk` em `mobile`.
O script Android usa a opção de linker documentada pelo anet upstream para
compatibilidade com Go moderno; consulte o relatório técnico antes da release.
Para um APK debug de piloto com identificador separado, defina
`GESTOR_REMOTE_PILOT=1` no ambiente do build. Ele aparece como **Gestor UFU
Remoto — Teste QR** e não substitui aplicativos assinados com outra chave.

Bindings: `dart run pigeon --input pigeons/ygg_transport.dart --dart_out
lib/core/network/ygg_transport.g.dart --kotlin_out
android/app/src/main/kotlin/br/ufu/gestor/mobile/YggTransport.g.kt
--kotlin_package br.ufu.gestor.mobile`, executado em `mobile` com Pigeon fixado.

**Desativar acesso remoto** encerra o transporte e os listeners do Gestor.
O baseline anterior está na referência `backup/pre-yggstack-20261223`.
