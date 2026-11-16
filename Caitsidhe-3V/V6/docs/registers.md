# Interface de software

AXI4-Lite de 32 bits, endereços **locais** de 8 bits. Endereços devem ser alinhados; offsets desconhecidos e tentativas de escrita em registradores somente leitura retornam `SLVERR`. AW e W podem chegar em qualquer ordem. WSTRB é respeitado por byte.

| Offset | Nome | Acesso | Significado |
|---|---|---|---|
| `0x00` | COMMAND | W / leitura zero | bit 0 START; bit 1 ACK. START tem prioridade se ambos estiverem ativos |
| `0x04` | STATUS | R | bit 0 BUSY; bit 1 DONE; bits 15:8 ERROR |
| `0x08` | VERSION | R | `0x00010000` |
| `0x0c` | COMPLETED_COOKIE | R | cookie capturado no START aceito |
| `0x10` | SOURCE_A | R/W | handle da primeira entrada |
| `0x14` | SOURCE_B | R/W | segunda entrada; ignorada em COPY |
| `0x18` | DESTINATION | R/W | handle do destino |
| `0x1c` | LENGTH | R/W | bytes; positivo, múltiplo de 4 |
| `0x20` | OPCODE | R/W | 0 COPY / bypass; 1 XOR |
| `0x24` | COOKIE | R/W | identificação de software |

`START` é aceito somente quando BUSY=0 e DONE=0. O job captura todos os parâmetros e o cookie. Alterações posteriores dos registradores não alteram o job em execução. START durante BUSY ou com conclusão pendente retorna `SLVERR`. ACK durante BUSY também retorna erro. IRQ permanece ativa enquanto DONE=1. Um job recusado por política é uma conclusão normal com ERROR diferente de zero, sem tráfego de memória.

Não há fila nesta versão: o software deve serializar o acesso ao controle. Use os mecanismos de ordenação de MMIO da plataforma antes de START e as barreiras/coerência de cache necessárias para compartilhar a RAM pública com o DMA. O IP não é cache-coerente.

## Erros de conclusão

| Código | Motivo |
|---|---|
| 0 | Sucesso |
| 1 | Handle inválido |
| 2 | Opcode desconhecido |
| 3 | Comprimento zero, desalinhado ou fora dos limites |
| 4 | Origem não publicada / invalidada por falha anterior |
| 5 | Destino igual a uma entrada; operação in-place não suportada |
| 6 | Violação de taint ou de destino |
| 7 | Falha na resposta AXI de leitura |
| 8 | Falha na resposta AXI de escrita |

Validação segue a ordem handle, opcode, publicação da origem, comprimento, alias e taint. Em falha de memória o destino permanece inválido para jobs posteriores. Uma nova operação válida pode sobrescrevê-lo e publicá-lo novamente. Escritas parciais não são revertidas.

## Mapa padrão da demonstração

RAM pública `[0x40000000, 0x40010000)`; privada `[0x40010000, 0x40020000)`. Os intervalos são semiabertos; a primeira posição privada é `0x40010000`.

| Handle | Base | Capacidade | Label fixo | Comprimento inicial | Válido no boot |
|---|---|---:|---|---:|---|
| `0x00010000` | `0x40000000` | 256 | PUBLIC | 256 | Sim, após provisionamento |
| `0x00010001` | `0x40010000` | 256 | PRIVATE | 256 | Sim, após provisionamento |
| `0x00010002` | `0x40010100` | 256 | ISOLATED | 256 | Sim, após provisionamento |
| `0x00010003` | `0x40000100` | 256 | PUBLIC | 0 | Não |
| `0x00010004` | `0x40010200` | 256 | PRIVATE | 0 | Não |
| `0x00010005` | `0x40010300` | 256 | ISOLATED | 0 | Não |
| `0x00010006` | `0x40010400` | 256 | PUBLIC | 0 | Não |

Handles têm geração fixa 1 e índice do slot. São referências validadas, não capabilities secretas: conhecer um handle não fornece identidade nem isolamento entre processos. Não existe desalocação/reutilização nesta versão.

Todos os jobs leem e escrevem a partir do começo dos objetos. LENGTH deve caber no comprimento publicado de cada origem e na capacidade do destino. Após sucesso, o comprimento do destino passa a ser LENGTH; uma cauda antiga fica inacessível a jobs que tentem ultrapassar o novo comprimento.

## Exemplos

Copiar 32 bytes privados para outro objeto privado:

```text
WRITE SOURCE_A    = 0x00010001
WRITE DESTINATION = 0x00010004
WRITE LENGTH      = 32
WRITE OPCODE      = 0
WRITE COOKIE      = 123
WRITE COMMAND     = 1
WAIT IRQ / STATUS.DONE
READ STATUS.ERROR             // 0
READ COMPLETED_COOKIE         // 123
WRITE COMMAND     = 2         // ACK
```

Para combinar privado A com público B, use SOURCE_A=`0x00010001`, SOURCE_B=`0x00010000`, DESTINATION=`0x00010004`, OPCODE=1. C permanece privado e em claro.

Trocar DESTINATION para `0x00010003` resulta em ERROR=6 antes de qualquer leitura ou escrita de memória. Usar `0x00010006` também é recusado: a localização na RAM privada não autoriza rebaixar o label para público.
