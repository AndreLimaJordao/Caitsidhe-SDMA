# Biblioteca C do Caitsithe

Esta biblioteca acrescenta a API C de comando/status ao projeto revisado. Não inclui Block Design, XSA, ELF ou execução no MicroBlaze V. Ela não modifica o RTL.

## Arquivos

- `caitsithe.h` / `caitsithe.c`: API independente do BSP, com callbacks de leitura/escrita ordenada de 32 bits.
- `caitsithe_mb_v.h` / `caitsithe_mb_v.c`: adaptação para Vitis standalone, usando `Xil_In32`, `Xil_Out32` e barreiras RISC-V.
- `demo_main.c`: exemplo de um único job; publica variáveis globais de diagnóstico para observar na simulação.
- `test_caitsithe.c`: testes C do contrato com MMIO simulado, executados no computador.

## No Vitis

1. Primeiro construir o hardware com MicroBlaze V + BRAM + interconexão AXI + AXI_LITE/TAGGED_EXPORT, exportar XSA e criar a plataforma standalone.
2. Adicionar `caitsithe.c`, `caitsithe_mb_v.c`, os dois headers e `demo_main.c` aos fontes da aplicação. Não adicionar `test_caitsithe.c` à aplicação embarcada: ele tem outro `main`.
3. Conferir `CAITSITHE_BASE_ADDR` em `demo_main.c` contra o Address Editor. Após empacotar o periférico, usar o símbolo real de base do `xparameters.h` gerado pelo BSP; o nome exato depende da instância e do fluxo.
4. Compilar para o MicroBlaze V RISC-V da plataforma. Não usar o compilador do MicroBlaze clássico. O adaptador exige `__riscv` e `xil_io.h` do BSP; ainda não foi compilado com o Vitis nesta entrega.
5. Associar o ELF ao processador para simulação e inicializar a BRAM. O testbench deve provisionar objeto, etiquetas, chaves e política e aguardar o scrub antes de liberar o processador.
6. Observar `demo_finished`, `demo_rc`, `demo_status`, `demo_length` e `demo_pass` na memória da aplicação. Eles não são portas RTL nem geram mensagens automaticamente; para avaliação automática, criar um monitor que consiga ler a memória ou um periférico explícito de conclusão.

Exemplo de uso:

```c
#include "caitsithe_mb_v.h"

caitsithe_device_t device;
caitsithe_result_t result;
caitsithe_rc_t rc = caitsithe_mb_v_init(&device, (uintptr_t)0x40000000u);
if (rc == CAITSITHE_OK) {
    rc = caitsithe_export(&device, UINT64_C(0x1024), 0x3000u, 100000u, &result);
}
/* rc == CAITSITHE_OK e result.length == 8 no fixture fornecido. */
```

## Contrato e limites

`caitsithe_init` só configura a estrutura em software. Não reseta, detecta, provisiona nem testa disponibilidade do hardware. O firmware deve aguardar a inicialização externa do sistema.

`caitsithe_export` escreve ID baixo/alto, operação 2, destino e doorbell, nessa ordem. Depois lê status até done, erro, rejeição ou esgotamento do orçamento. O comprimento só é lido em sucesso. Erro e rejeição têm precedência sobre done quando os bits aparecem juntos. O status bruto é preservado em `result.status`.

| Retorno | Significado |
|---|---|
| `CAITSITHE_OK` | Hardware sinalizou done e a leitura do comprimento terminou |
| `CAITSITHE_ERROR` | Bit de erro do processamento |
| `CAITSITHE_REJECTED` | Bit de rejeição da solicitação |
| `CAITSITHE_TIMEOUT` | Esgotado o número máximo de consultas de status |
| `CAITSITHE_IO_ERROR` | Callback da plataforma detectou erro de acesso |
| `CAITSITHE_INVALID_ARGUMENT` | Argumento inválido, callback ausente ou base sem alinhamento de 256 bytes |

`CAITSITHE_OK` não valida ciphertext/tag nem exige comprimento 8: o comprimento depende do objeto. A aplicação do fixture confere esse valor; o testbench integrado é responsável por comparar os bytes criptográficos.

O limite é um **número de leituras**, não microssegundos ou milissegundos. Não limita uma instrução MMIO bloqueada no barramento. Em particular, o AXI_LITE pode reter a resposta do doorbell enquanto `cmd_ready=0`. Para timeout de tempo real ou do barramento, é necessária uma extensão de plataforma/hardware.

O adaptador Vitis não captura exceções: `Xil_In32`/`Xil_Out32` não retornam RRESP/BRESP. Portanto, não converte automaticamente SLVERR em `CAITSITHE_IO_ERROR`. Esse retorno pode ser testado com mocks ou usado por uma futura adaptação com tratamento de falhas definido pela plataforma.

Não há mutex nem controle de múltiplos solicitantes. Serializar chamadas e usar inicialmente um job. Após timeout/erro de I/O, resolver o job anterior antes de reenviar. Timeout não cancela a operação. Não reinicializar apenas a estrutura C para fingir que o hardware ficou disponível.

A publicação ocupa o banco de staging até `trusted_clear` e scrub. Essa limpeza continua no domínio confiável. A API não recebe chaves, não escreve plaintext e não lê ciphertext, tag ou nonce: essas funções não existem no mapa AXI atual. O destino é um endereço/metadado autorizado pelo núcleo, não um ponteiro de buffer de retorno para o programa C.

A região de periféricos deve ser configurada como I/O não cacheado. `volatile` evita certas otimizações do compilador, mas não substitui as barreiras de ordenação do processador. O adaptador usa `fence iorw, iorw` antes/depois dos acessos.

## Teste no computador

Compilar somente o núcleo portável e o teste:

```text
gcc -std=c11 -Wall -Wextra -Werror -pedantic caitsithe.c test_caitsithe.c -o test_caitsithe
```

Executar `test_caitsithe` (ou `test_caitsithe.exe` no Windows). Os testes verificam ID de 64 bits, base alternativa, sequência de comando, sucesso, erro, rejeição, precedência de bits, orçamento de polling, falhas em cada etapa de acesso e argumentos inválidos.

Esses testes validam o contrato da biblioteca com o modelo de registradores. Não executam instruções MicroBlaze V nem demonstram o ELF acessando o RTL. Esse é o próximo teste de integração após a montagem do sistema.

## Referências

- [AMD xil_io.h — Xil_In32 e Xil_Out32](https://github.com/Xilinx/embeddedsw/blob/master/lib/bsp/standalone/src/common/xil_io.h)
- [AMD MicroBlaze V — instruções, incluindo FENCE](https://docs.amd.com/r/en-US/ug1629-microblaze-v-user-guide/Instructions)
