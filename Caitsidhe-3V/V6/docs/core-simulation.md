# Core conectado e simulação de firmware

O SoC de referência é elaborado com LiteX/Migen e instancia o RTL oficial do PicoRV32, o Caitsidhe gerado por SpinalHDL e seu firewall. A simulação usa Icarus e executa instruções RV32I de binários C reais. Não usa QEMU nem substitui o DMA por um modelo funcional em Python.

## Topologia

```mermaid
flowchart LR
    CPU[PicoRV32 RV32I] --> DEC[Decoder AXI-Lite]
    DEC --> BOOT[SRAM de boot e stack]
    DEC --> CTRL[Caitsidhe AXI-Lite]
    DEC --> DIAG[Console e diagnóstico de simulação]
    DEC --> BRIDGE[AXI-Lite para AXI4]
    BRIDGE --> FW[Firewall do Core]
    FW --> ARB[Árbitro AXI]
    DMA[Caitsidhe MM2S/S2MM] --> ARB
    ARB --> RAM[SRAM AXI pública e privada]
```

PicoRV32: RV32I, sem cache, sem multiplicação/divisão, com shifter e detecção de instrução inválida. O código é compilado com Clang/LLD para `riscv32-unknown-elf`, ABI `ilp32`, sem libc. Um startup limpa BSS e inicializa stack; o runtime mínimo fornece cópias de estruturas requeridas pelo compilador.

O IP Caitsidhe e seus wrappers continuam independentes desse Core. O módulo `PicoCaitsidheSoC` é uma referência de integração e possui portas de observação exclusivas do testbench. **Esse top de simulação não é uma configuração de segurança para produção:** a porta de probe da RAM não deve ser exposta em hardware final.

## Mapa de endereços do Core

| Intervalo | Função | Observação |
|---|---|---|
| `[0x00000000, 0x00010000)` | SRAM de código, dados e stack | Domínio público do software |
| `[0x20000000, 0x20000100)` | Controle Caitsidhe | Registradores locais do IP |
| `[0x20000100, 0x20000200)` | Diagnóstico | Periférico exclusivo da simulação |
| `[0x40000000, 0x40010000)` | RAM pública dos objetos | Acesso do Core atravessa firewall |
| `[0x40010000, 0x40020000)` | RAM privada dos objetos | Acesso direto do Core recusado |

Endereços não mapeados recebem SLVERR. O Core não possui outro mestre nem caminho de debug até a memória de objetos.

No periférico de diagnóstico, os offsets são: `0x00` escrita de caractere, `0x04` saída do firmware, `0x08` contador de respostas de leitura com erro, `0x0c` contador de respostas de escrita com erro, `0x10` nível da IRQ do Caitsidhe e `0x14` contador de ciclos.

O PicoRV32 AXI oficial **não tem entradas RRESP/BRESP**. O firewall retorna esses sinais normalmente, mas o Core não gera exceções RISC-V de load/store com base neles. O monitor de diagnóstico conta as respostas de erro consumidas pelo Core. `firewall_probe` verifica os contadores e a leitura zerada; o testbench verifica que o payload privado não mudou.

A IRQ do Caitsidhe está conectada à entrada do Core e ao diagnóstico, mas `ENABLE_IRQ=0`. A biblioteca e os exemplos usam polling; não há ISR nem `WFI` nesta integração.

## Provisionamento e verificações

A fixture confiável inicializa a RAM antes da liberação de reset:

```text
slot 0 PUBLIC:   palavra[i] = 0x12340000 + i
slot 1 PRIVATE:  palavra[i] = 0xdead0000 + i
slot 2 ISOLATED: palavra[i] = 0xca110000 + i
demais posições:             0xbad0bad0
```

Cada execução reinicia o SoC e provisiona uma imagem nova. O Core não recebe uma API para provisionar os slots privados. O probe é um leitor da memória controlado somente pelo testbench; ele permite verificar o XOR privado sem devolver esses bytes ao firmware.

O testbench verifica resultados e contagens exatas de acessos DMA, payloads de origem preservados, destinos intactos após rejeições, ausência de encaminhamento privado pela porta do Core, framing das respostas de leitura e ACK da IRQ. No exemplo assíncrono também confirma que instruções do Core são recebidas durante a atividade do DMA.

O alvo da RAM de objetos é uma SRAM AXI nativa, de acessos alinhados de 32 bits e um beat, com respostas estáveis e IDs preservados. Requisições não suportadas recebem erro e são drenadas. O caminho usa diretamente o protocolo AXI do SDMA, sem um bridge AXI→AXI-Lite nesse alvo.

O gerador utiliza `litex.gen.fhdl.verilog.convert` em modo de simulação (`regular_comb=False`) e reset explícito (`regs_init=False`). Essa configuração evita ciclos de avaliação e inicialização incompleta de blocos `always @(*)` na combinação de versões Migen/Icarus usada aqui.

## Reproduzir

Pré-requisitos: dependências Python de `integration/requirements.txt`, RTL do Caitsidhe gerado, LLVM com Clang/LLD/llvm-ar/llvm-objcopy e Icarus. Versões usadas: LLVM 22.1.8, Icarus 13.0, LiteX 2024.12, Migen 0.9.2, Python 3.14. PicoRV32 na revisão fixa registrada em `third_party/picorv32/README.md`, com licença ISC preservada.

No Windows deste workspace:

```powershell
./scripts/sbt.ps1 'runMain sdma.Generate'
./scripts/sim-core.ps1 -HostCc C:/msys64/ucrt64/bin/gcc.exe
# Selecionar um exemplo:
./scripts/sim-core.ps1 -Example private_xor
```

Com ferramentas no PATH, inclusive em Linux:

```sh
python sim/soc/run.py --host-cc gcc
python sim/soc/run.py --example public_copy
```

`--llvm-bin` e `--iverilog-bin` selecionam toolchains; `--trace` imprime os primeiros ciclos e eventos de memória; `--timeout` limita o tempo real de cada simulação. No Codex Windows usado aqui, o Icarus precisou executar fora do sandbox para iniciar os processos auxiliares.

Saídas em `sim/build/soc/`:

- `libcaitsidhe.a`: biblioteca RV32I usada pelos exemplos.
- `results.json`: lista dos exemplos concluídos na execução corrente.
- `<exemplo>/firmware.elf`, `.bin` e `.map`.
- `<exemplo>/PicoCaitsidheSoC.v` e imagens de inicialização das memórias.
- `<exemplo>/soc.vvp` e `run.log`.

## Resultado verificado em 16/11/2026

| Exemplo | Leituras DMA | Escritas DMA | Erros de acesso do Core | Resultado |
|---|---:|---:|---|---|
| `public_copy` | 64 | 64 | 0 | PASS |
| `private_xor` | 128 | 64 | 0 | PASS |
| `policy_denials` | 0 | 0 | 0 | PASS |
| `async_poll` | 64 | 64 | 0 | PASS |
| `firewall_probe` | 0 | 0 | 1 leitura + 1 escrita | PASS |

Os testes nativos da biblioteca também passaram, incluindo versionamento, ordem dos registradores e barreiras, validação, BUSY/conclusão pendente, cookies, erros de hardware e recuperação após timeout sem cancelamento.

Esses resultados validam os exemplos neste SoC. Síntese, temporização, FPGA, coerência de caches, IRQ com ISR, isolamento por processo e prova formal permanecem fora desta etapa.
