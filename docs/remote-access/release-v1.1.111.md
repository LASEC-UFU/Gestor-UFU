# Gestor UFU v1.1.111

Contas Pessoais Windows: rolagem da roda mais suave nos dois eixos, incluindo
Alt + roda horizontal. Reduz a distância por giro e aplica transição curta
por requestAnimationFrame. Giros consecutivos acumulam o destino; inverter
o sentido ou trocar de eixo descarta a inércia anterior. Clicar, usar o
teclado ou mover a barra de rolagem interrompe a animação. A preferência do
sistema por movimento reduzido desativa a transição, mantendo a distância
menor. Mantém a correção dos eventos enviados pelo WebView para (0,0).

Validação no WebView2 real deste computador com entrada da roda Windows e
dados sintéticos: um giro passou de 400 para 72 pixels CSS, com dez posições
intermediárias observadas. Confirmados roda vertical e Alt + roda horizontal.
Isso mede o ambiente de teste; a distância depende do dispositivo/configuração.
Evidência local: build/contas-wheel-native/smooth-validation.json.

Regressão no Edge confirma movimento progressivo, movimento reduzido,
cancelamento, sentidos inversos, campos/rascunhos intactos e encaminhamento
da roda nativa. Teste do editor unificado também aprovado.

Windows/Android 1.1.111+112. Mudança na interface Windows; Android mantém
suas funções atuais e a assinatura de teste existente no pipeline.
