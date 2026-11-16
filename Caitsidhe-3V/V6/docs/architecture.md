# Arquitetura do MVP e contrato de segurança

## Caminho implementado

```text
Core --AXI-Lite--> staging -> snapshot -> validação -> sequenciador
                                                        |
RAM --AXI4--> MM2S -> COPY/XOR -> SecureBeat -> pipe -> guarda S2MM --AXI4--> RAM

Core --AXI4--> CoreFirewall --+
                             +--> árbitro LiteX --> controlador RAM
SDMA --AXI4------------------+
```

Um clock, reset síncrono ativo alto e um job em execução. Independência do Core significa execução assíncrona ao software; não há CDC no MVP. Cada palavra usa transações AXI4 de um beat e 32 bits alinhados. Isso simplifica a associação entre respostas, job e taint, com baixo throughput intencional.

COPY seleciona o bypass. XOR lê A e B sequencialmente e combina palavras correspondentes. O label é calculado a partir das duas entradas antes de iniciar o job. A estrutura SecureBeat transporta `data`, `keep`, `last`, `taint`; todos atravessam o mesmo registrador valid/ready. O caminho é interno ao SDMA, sem porta para injetar dados ou labels a partir do Core. Não há roteamento livre de periféricos nesta versão.

## Objetos e fluxo

Metadados são internos, com bases/capacidades/labels definidos na elaboração. Comprimento e publicação são registradores atualizados pelo SDMA. O Core não edita metadados. O compilador da configuração recusa sobreposição física entre objetos, evitando aliases com labels incompatíveis.

Para operações comuns, `result_taint = max(input_taints)`. Só é permitido escrever quando `result_taint <= destination_label`. O label do slot permanece fixo, inclusive após uma escrita de nível inferior. Objetos PRIVATE e ISOLATED só podem ser configurados na RAM privada. Uma guarda adicional no consumidor da stream repete a checagem de taint e da localização antes de habilitar AW ou W.

Objetos públicos podem residir na RAM privada. O Core não pode endereçá-los diretamente, mas o SDMA pode copiá-los para um slot público na RAM pública. Localização física e confidencialidade são conceitos separados.

Após validar todos os parâmetros, o destino fica inválido. Só volta a ser válido depois da última resposta de escrita sem erro; falhas deixam o destino inválido. Esse protocolo fornece publicação para consumidores internos ao SDMA, não atomicidade física: um observador da RAM pública pode ver escritas públicas parciais. Não há rollback nem staging integral.

## Firewall

O firewall valida o intervalo inteiro da requisição usando aritmética alargada, incluindo overflow, fronteira pública/privada, alinhamento, tamanho de acesso e limite de 4 KiB. São aceitos INCR alinhados de 32 bits e FIXED de um beat. WRAP, narrow e exclusive são recusados. AR e AW são capturados antes de encaminhar qualquer endereço; leituras/escritas avançam independentemente.

Leitura recusada produz ARLEN+1 beats zerados com SLVERR e ID original. Escrita recusada consome AWLEN+1 beats e só então devolve SLVERR. WVALID pode chegar antes de AWVALID; WREADY permanece baixo até existir um endereço capturado. Nenhum endereço recusado é encaminhado à RAM.

A identificação do SDMA vem da conexão física: ele entra no árbitro por sua própria porta, depois do firewall do Core. Os bits PROT e IDs AXI enviados pelo Core não concedem acesso privado.

## Pressupostos e limites

- O Core pode controlar todos os comandos e o conteúdo da RAM pública. Os mestres AXI continuam obedecendo ao protocolo de barramento; hardware hostil que viole framing/handshakes não está coberto.
- O firewall deve interceptar TODOS os caminhos não confiáveis, incluindo outros DMAs, acessos de instrução, aliases, caches e debug. O exemplo protege uma porta de RAM, não descobre caminhos alternativos automaticamente.
- RAM/controlador, políticas elaboradas, RTL dos motores e interconnect pertencem à base confiável. Sem proteção física da RAM e sem criptografia de memória.
- Só há um domínio solicitante. O MVP garante restrições de fluxo, não autentica processos, não possui ACL de leitura/escrita por objeto e não torna as operações sobre objetos inacessíveis ao Core comprometido.
- ISOLATED restringe a localização e a propagação de dados. Ainda não implica semântica de chave nem proteção contra sobrescrita de uma referência de autenticidade. Não conecte esses objetos a um oráculo antes de implementar políticas de uso e integridade.
- PUBLIC significa não confidencial; não significa autêntico. Não há labels de integridade. Entradas públicas podem mudar durante uma operação; para snapshots estáveis será necessário staging protegido ou protocolo de posse imposto por hardware.
- Payloads de slots inicialmente válidos devem ser provisionados por uma entidade confiável antes de TODA liberação de reset, inclusive reset quente. Reset isolado acessível ao Core poderia republicar metadados iniciais sobre conteúdo residual; ele não é permitido pelo contrato de integração.
- Reset durante transações exige reset coordenado do interconnect/controlador. Não há cancelamento seguro de transações, timeout interno ou drenagem de falhas de protocolo. Um alvo que não responde pode manter BUSY indefinidamente.
- Não há mitigação de canais laterais por tempo, arbitragem, comprimento, energia ou status. Nenhuma prova de não interferência ou certificação é reivindicada.

## Validação

Testes de configuração verificam que aliases, partições atravessadas, overflow de alocação e labels inválidos são recusados. Os testes SystemVerilog instanciam os módulos Verilog gerados, sem substituir o datapath por um modelo de software.

SDMA: COPY/XOR com conferência do payload, taint das duas entradas, público na RAM privada, comandos recusados sem transações de memória, handles forjados, origem inválida, tamanhos, proibição de in-place, WSTRB, AW/W em ambas as ordens, estabilidade sob backpressure, snapshot de comandos/cookie, IRQ/ACK, falhas de leitura/escrita e recuperação. Firewall: limites, overflow, bursts recusados de 256 beats, ID/respostas, estabilidade sob stall, W antes de AW e leitura/escrita concorrentes.

O teste LiteX elabora os wrappers, confere presença, direção e largura de cada porta contra o Verilog e elabora o subsistema com arbitragem. Esse teste cobre interfaces e elaboração; coerência de caches, síntese, timing, integração em placa e prova formal permanecem pendentes.

A referência [Core conectado e simulação de firmware](core-simulation.md) acrescenta um SoC LiteX com PicoRV32 executando cinco exemplos C contra o RTL real. Isso cobre uma integração completa em simulação; integração em placa, síntese e os demais itens acima continuam pendentes.

## Evolução prevista

1. Políticas de leitura/escrita/derivação por objeto e contexto autenticado por um monitor/hardware externo ao Core comprometível. Um PID escrito pelo Core não é identidade confiável.
2. Alocação dinâmica, handles com geração mutável, locks, política de reset, descarte/limpeza e cabeçalhos protegidos. Guardar política de exportação separada do taint.
3. Roteamento entre wrappers de processamento aprovados. Seleção travada por job; controles dependentes de segredos também participam do taint. Largura/bursts/FIFOs maiores e concorrência somente com associação explícita de contexto.
4. C derivado de A/B pode receber uma nova política PC e uma chave KC independente. As políticas de derivação de A/B precisam autorizar PC; o Core não pode escolher uma chave conhecida para exportar uma cópia do segredo.
5. Key Manager com porta dedicada de segredo, primitivas criptográficas aprovadas e exportação autenticada. Um payload ISOLATED não é exportável por ser cifrado. Resultado público só pode ser criado por um wrapper de liberação com autorização específica.
6. Oráculo com predicado, referência, contexto, sessão e limite de tentativas autorizados. Uma decisão observável é liberação de informação; autorizações de ações protegidas devem ser consumidas no domínio seguro, por exemplo como capabilities internas.
7. Verificação formal das guardas, bursts, associação entre contexto e payload, propagação de fluxo implícito e ausência de saídas indevidas; análise dos canais laterais do sistema completo.

## Referências de integração

- [SpinalHDL AXI4](https://spinalhdl.github.io/SpinalDoc-RTD/master/SpinalHDL/Libraries/Bus/amba4/axi4.html)
- [SpinalHDL Stream](https://spinalhdl.github.io/SpinalDoc-RTD/master/SpinalHDL/Libraries/stream.html)
- [Template sbt oficial](https://github.com/SpinalHDL/SpinalTemplateSbt)
- [LiteX AXI](https://github.com/enjoy-digital/litex/tree/2024.12/litex/soc/interconnect/axi)
