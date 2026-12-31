## Contas pessoais — rolagem e desempenho

- A primeira faixa agora tem um botão para mostrar ou recolher a barra de ações, preservando a seleção e os rascunhos.
- A roda do mouse rola na vertical. Com Alt pressionado, rola na horizontal; ao soltar Alt, retorna à vertical.
- O encaminhamento no Windows usa a posição atual do cursor e o estado das teclas do sistema, evitando rolagem duplicada e Alt preso.
- Menus e diálogos mantêm a própria rolagem. Rolar sobre campos numéricos não altera os valores.
- O clique comum atualiza o destaque uma vez, sem reconstruir o editor, remontar a janela ou refazer varreduras de visibilidade.
- Mesclagens verticais sobrepostas são mantidas em blocos inteiros, permitindo virtualizar tabelas grandes.
- Código de menus antigos, variáveis sem uso e verificações duplicadas foi removido.

Validação local: 88 testes JavaScript, 13 testes Flutter, testes de interface e análise estática sem problemas. As verificações cobrem copiar/colar, arraste, cálculos, mesclagens, modos e rascunhos.

Na comparação sintética com 600 contas e mesclagens, o tempo mediano do evento de clique caiu de 38,4 ms para 2,0 ms, e o próximo quadro de 91,3 ms para 20,2 ms. Esses números são de Edge headless na mesma máquina; variam conforme o arquivo e o equipamento.

A atualização preserva os dados pessoais e a estrutura de armazenamento.
