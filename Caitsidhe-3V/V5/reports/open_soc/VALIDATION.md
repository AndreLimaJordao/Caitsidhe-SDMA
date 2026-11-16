# Validação da plataforma RISC-V aberta

## Resultado atual

Foram aprovados sete cenários HDL com compilação, link e execução terminando em zero no Verilator 5.054/G++ 16.2.0, além do teste C de contrato no GCC. Os arquivos de firmware RV32I foram compilados com Clang/LLD 22.1.8, com warnings tratados como erro.

| Cenário | Resultado |
|---|---|
| CPU C: exportação autorizada após ID inexistente rejeitado | PASS; 724 buscas, 2 solicitações, 2 leituras de payload |
| CPU C: objeto adulterado | PASS; 701 buscas, 2 solicitações, 0 leituras de payload |
| CPU C: classificação incompatível | PASS; 699 buscas, 2 solicitações, 1 leitura de payload, 1 evento de erro |
| CPU C: leitura de endereço privado | PASS; DECERR e falha persistente da ponte, sem solicitações ao núcleo |
| Ponte AXI4-Lite | PASS; canais independentes, backpressure, respostas de erro, timeout e reset |
| Fabric/RAM AXI4-Lite | PASS; strobes, decodificação, erros, retenção de resposta e reset parcial |
| Regressão do núcleo com etiquetas | PASS; exportação, etiqueta inválida, rota proibida, conteúdo adulterado |
| Biblioteca C no host | PASS; contrato com MMIO mock |

O firmware C usa o driver real e executa no RTL do PicoRV32. O programa é carregado como uma imagem de RAM derivada do ELF; as respostas do periférico vêm do núcleo Caitsithe. O testbench controla somente o ambiente confiável e observa os resultados. Não se trata de um mestre AXI de testbench substituindo a CPU nesses quatro cenários.

`results.json` contém os resultados e métricas; cada subpasta preserva os comandos e códigos de saída das etapas. `soc_export.vcd` é a forma de onda da execução aprovada com tracing. As 724 buscas não são uma medida de instruções aposentadas.

## Ferramentas e ressalvas

A compilação Verilator produziu warnings de timescale, largura e case incompleto, principalmente no RTL pré-existente; estão preservados em `verilate.log`. O fluxo usa `-Wno-fatal`, mas não ignora erros de compilação. Não é um lint livre de warnings nem prova formal.

O Icarus Windows continuou apresentando `0xC0000005`, inclusive em uma distribuição nova. Seus artefatos foram usados apenas para diagnóstico. A aprovação final acima depende dos builds limpos do Verilator e de cada compilação C++/link com código zero. A configuração Make também encontrou erro do processo no ambiente; o backend nativo Python evita essa dependência e foi o utilizado na aprovação.

Foram corrigidos o bloqueio em rejeição precoce de ID, a duplicação de eventos de erro durante cancelamento e duas construções de SystemVerilog para portabilidade. Veja `docs/OPEN_RISCV_SOC.md`. Os relatórios da renomeação anteriores a essas correções são históricos.

Não houve síntese/implementação em FPGA, execução MicroBlaze V ou validação de AXI4 com bursts. A interface integrada é AXI4-Lite. A memória e o provisionamento privados ainda são fornecidos pelo testbench. O firmware, as chaves e os objetos de teste são didáticos.
