# Biblioteca C do Caitsidhe

API C11 sem alocação dinâmica, threads ou dependência de sistema operacional. Arquivos públicos: `include/caitsidhe.h` e `src/caitsidhe.c`. A API utiliza handles de objetos; endereços e handles da demonstração ficam separados em `platform/demo_platform.h`.

## Uso bloqueante

```c
#include "caitsidhe.h"

caitsidhe_t device = {0};
caitsidhe_result_t result;
caitsidhe_command_t command = {
    .opcode = CAITSIDHE_XOR,
    .source_a = 0x00010001,       /* privado */
    .source_b = 0x00010000,       /* público */
    .destination = 0x00010004,    /* privado */
    .length = 256,
    .cookie = 42
};

int rc = caitsidhe_init_mmio(&device, 0x20000000);
if (rc == CAITSIDHE_OK) {
    rc = caitsidhe_execute(&device, &command, 20000, &result);
    if (rc == CAITSIDHE_OK && result.hardware_error == CAITSIDHE_HW_OK) {
        /* Resultado privado disponível para outro job do Caitsidhe. */
    }
}
```

`caitsidhe_execute` submete, espera e reconhece a conclusão. Um retorno `CAITSIDHE_OK` significa que a sequência terminou; o resultado do job está em `result.hardware_error`. Por exemplo, uma tentativa de privado → público conclui com `CAITSIDHE_OK` na API e `CAITSIDHE_HW_POLICY` no resultado.

## Uso assíncrono

```c
int rc = caitsidhe_copy(&device, 0x00010000, 0x00010003, 256, 123);
if (rc == CAITSIDHE_OK) {
    /* O Core pode realizar outras tarefas aqui. */
    rc = caitsidhe_poll(&device, &result);
    if (rc == CAITSIDHE_EAGAIN) {
        /* Ainda não concluiu; consultar novamente mais tarde. */
    } else if (rc == CAITSIDHE_OK) {
        /* Examinar result.cookie e result.hardware_error. */
        rc = caitsidhe_ack(&device);
    }
}
```

`copy`, `xor` e `submit` retornam após programar START; não esperam o payload. `poll` e `wait` preservam a conclusão até `ack`. O fluxo é apropriado também para um integrador que acorde a tarefa pela IRQ e depois consulte o resultado. Os exemplos desta versão não instalam ISR.

## Funções

| Função | Comportamento |
|---|---|
| `caitsidhe_init` | Instala callbacks de I/O e verifica a versão do IP |
| `caitsidhe_init_mmio` | Backend MMIO direto, com barreiras e validação da versão |
| `caitsidhe_get_status` | Lê BUSY, DONE e erro bruto |
| `caitsidhe_submit` | Programa um comando e inicia o job |
| `caitsidhe_copy` / `caitsidhe_xor` | Atalhos assíncronos para as duas operações |
| `caitsidhe_poll` | Retorna resultado ou `EAGAIN` |
| `caitsidhe_wait` | Consulta até `max_polls` vezes, sem ACK automático |
| `caitsidhe_ack` | Libera a conclusão e desativa a IRQ |
| `caitsidhe_execute` | Submete, espera e faz ACK de uma conclusão recebida |

Os erros da API são negativos: `EINVAL`, `EVERSION`, `EBUSY`, `EAGAIN`, `ETIMEOUT`, `EPENDING` e `EPROTO`. Os erros de hardware são os códigos 0–8 do [mapa de registradores](../docs/registers.md).

`max_polls` é uma contagem de consultas, não um prazo em milissegundos. Zero retorna timeout sem consultar a conclusão. **Timeout não cancela o DMA e não faz ACK.** Continue com `poll`/`wait` e reconheça a conclusão antes de reutilizar os objetos ou submeter outro job.

## Contrato de integração

- Inicialize o dispositivo antes de usar a API. A inicialização malsucedida invalida o dispositivo.
- Um único proprietário deve controlar o IP. Serialize tarefas e ISRs; o dispositivo tem um job e uma conclusão por vez.
- `EBUSY` indica job em andamento; `EPENDING` indica uma conclusão aguardando ACK. O driver não descarta resultados automaticamente ao submeter.
- O driver valida opcode e comprimento básico. Handles, capacidade e taint continuam sendo validados pelo hardware, inclusive contra software que ignore esta biblioteca.
- O backend RISC-V executa `fence iorw, iorw`. Barreiras não limpam/invalida caches. O SoC de demonstração não tem cache; outras plataformas devem tratar coerência e ordenação de MMIO.
- Para outra arquitetura ou transporte, forneça callbacks `read32`, `write32` e `barrier` por `caitsidhe_io_t`. O fallback C11 de barreira do backend direto não substitui os requisitos de MMIO específicos de toda plataforma.
- Os callbacks não retornam códigos de falha de barramento. Exceções de MMIO são responsabilidade da plataforma. No PicoRV32 de referência, um monitor separado registra as respostas AXI de erro.
- Handles são referências de objetos estáticos, não tokens de autenticação ou ACL por processo.

## Compilar a biblioteca

O runner `sim/soc/run.py` gera `sim/build/soc/libcaitsidhe.a` para RV32I e liga todos os exemplos contra esse arquivo. Para compilar diretamente:

```sh
clang --target=riscv32-unknown-elf -march=rv32i -mabi=ilp32 \
  -std=c11 -Os -ffreestanding -fno-builtin -Isoftware/include \
  -c software/src/caitsidhe.c -o caitsidhe.o
llvm-ar rcs libcaitsidhe.a caitsidhe.o
```

Para outro Core, compile o mesmo fonte com sua toolchain e um backend de I/O apropriado. As rotinas de startup, linker e runtime em `platform/` pertencem à demonstração bare-metal; não são exigidas pela API em um sistema que já tenha runtime.

Teste nativo independente do RTL:

```sh
gcc -std=c11 -Wall -Wextra -Werror -pedantic -Isoftware/include \
  software/src/caitsidhe.c software/tests/test_caitsidhe.c -o test_caitsidhe
./test_caitsidhe
```

## Exemplos executados no Core

| Arquivo | O que verifica |
|---|---|
| `examples/public_copy.c` | CPU prepara dados públicos; DMA copia 256 bytes; CPU confere o payload |
| `examples/private_xor.c` | Privado XOR público → privado; testbench confere o resultado sem leitura privada pelo Core |
| `examples/policy_denials.c` | Três fluxos proibidos; nenhuma transação DMA e destinos preservados |
| `examples/async_poll.c` | Core trabalha durante DMA, observa BUSY/IRQ, preserva resultado e executa ACK |
| `examples/firewall_probe.c` | Load e store privados recebem SLVERR; leitura zerada e memória preservada |
