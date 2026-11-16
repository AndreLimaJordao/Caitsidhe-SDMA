# Caitsithe com CPU RISC-V aberta

## Entrega

Foi integrado o **PicoRV32**, configurado como RV32I, a uma ponte **AXI4-Lite de 32 bits**, RAM de 64 KiB, mailbox de demonstração e ao periférico Caitsithe. O firmware é C freestanding, compilado para RISC-V, com startup assembly e linker script. A CPU executa o driver `caitsithe.c` original, com uma nova camada MMIO independente do Vitis.

AXI4-Lite é a interface de controle usada nesta plataforma. Não foram implementados bursts, IDs ou múltiplas transações pendentes de AXI4 completo.

```text
PicoRV32 (RV32I)
      │ interface nativa de memória
picorv32_axi_master
      │ AXI4-Lite: AW/W/B/AR/R
caitsithe_axi_memory
      ├── RAM: instruções, dados e pilha
      ├── mailbox: diagnóstico da demonstração
      └── caitsithe_axi_lite → caitsithe_mmio → comando/status
                                                   │
                                             caitsithe_top
                                                   │
                         memória privada e provisionamento no testbench
```

O módulo `caitsithe_riscv_platform` contém CPU, ponte, RAM, decodificação e o periférico AXI. O testbench `tb_caitsithe_soc` liga o núcleo de processamento completo e fornece suas interfaces confiáveis. O mesmo firmware e RTL são usados nos cenários positivo e de adulteração/etiqueta; o testbench muda o ambiente privado, não as respostas MMIO.

## Mapa de endereços da CPU

| Região | Uso |
|---|---|
| `0x00010000–0x0001FFFF` | RAM de 64 KiB, programa/dados/pilha |
| `0x40000000–0x400000FF` | Registradores do Caitsithe, mapa anterior preservado |
| `0x50000000–0x50000013` | Mailbox de simulação, cinco palavras |
| Demais endereços | DECERR; a ponte sinaliza falha e interrompe a CPU |

Reset PC = `0x10000`; SP inicial = `0x20000`, primeiro endereço acima da RAM. O objeto privado usa `0x1000` no domínio do núcleo e está fisicamente fora do barramento da CPU. A RAM do processador foi colocada em outra região para tornar esse isolamento observável no teste de leitura proibida.

Mailbox: `+0x00` conclusão (escrita `0xC0DECA17` = sucesso do firmware); `+0x04` etapa; `+0x08` status Caitsithe; `+0x0C` comprimento; `+0x10` retorno do driver. A mailbox é apenas diagnóstico. O testbench não confia apenas na palavra de sucesso: confere eventos do núcleo e os bytes criptográficos.

## Executar sem recompilar o firmware

As imagens `.mem` e seus ELF correspondentes estão incluídos em `firmware/open_riscv/images`. Não é preciso instalar Vitis ou compilador RISC-V para executar essas imagens na simulação.

Com Python, Verilator 5 e um compilador C++20 funcional, na raiz do projeto:

```bash
python3 scripts/test_open.py --test soc_export --simulator verilator --trace --timeout 300
python3 scripts/test_open.py --test soc_tampered --simulator verilator --timeout 300
python3 scripts/test_open.py --test soc_bad_tag --simulator verilator --timeout 300
python3 scripts/test_open.py --test soc_private_read --simulator verilator --timeout 300
```

No Ubuntu/Debian, as ferramentas podem ser instaladas com `sudo apt install verilator g++ python3 gtkwave`. A execução registrada nesta entrega usou Verilator **5.054** e G++ **16.2.0**, no Windows. Outras versões precisam completar os mesmos testes; o lançador não aceita erro de compilação como sucesso.

No Windows, uma instalação MSYS2 UCRT64 pode fornecer Verilator e G++. Dentro do terminal UCRT64, instalar `mingw-w64-ucrt-x86_64-verilator` e `mingw-w64-ucrt-x86_64-gcc`. Depois, no PowerShell, na raiz do projeto:

```powershell
python scripts/test_open.py --test soc_export --simulator verilator --trace --timeout 300 --verilator C:/msys64/ucrt64/bin/verilator_bin.exe --verilator-root C:/msys64/ucrt64/share/verilator --cxx C:/msys64/ucrt64/bin/g++.exe
```

Substituir apenas o seletor `soc_export` para executar os outros cenários. O backend padrão de compilação C++ é nativo: usa Python para compilar os arquivos indicados pelo manifesto de classes do Verilator e não precisa de Bash, Perl ou Make para esse passo. Um backend Make opcional está disponível por `--build-tool make`.

Também há suporte a Icarus/VVP:

```text
python scripts/test_open.py --test soc_export --trace
```

Contudo, a instalação Icarus Windows disponível nesta sessão continuou retornando `0xC0000005`. A validação limpa desta entrega foi obtida com Verilator; artefatos emitidos por compilações Icarus malsucedidas não foram usados como critério de aprovação.

## Critérios de aceitação

| Teste | Comportamento conferido |
|---|---|
| `soc_export` | CPU inicializa RAM/pilha/BSS, envia ID inexistente e recebe rejeição, depois exporta ID `0x1024`; ciphertext/tag/nonce conferem |
| `soc_tampered` | Mesmo C recebe rejeição ao solicitar objeto com payload adulterado; zero leituras de payload pelo DMA de exportação |
| `soc_bad_tag` | Mesmo C recebe erro por classificação incompatível; nenhum resultado público |
| `soc_private_read` | Firmware específico tenta ler `0x1000`; DECERR gera falha persistente da ponte e nenhuma solicitação ao Caitsithe |
| `axi_master` | AW/W em ordens distintas, backpressure AR, SLVERR, DECERR, timeout e recuperação por reset |
| `axi_fabric` | Strobes por byte na RAM, retenção de resposta, erros de endereço/direção e reset de transação parcial |
| `tagged_export` | Regressão do núcleo existente com exportação e cenários negativos |
| `driver` | Contrato C com MMIO mock, separado do teste de CPU |

Os testes de CPU registram `SOC METRICS`. No cenário autorizado foram observadas **724 buscas de instrução**, duas solicitações e duas leituras de payload. Esse número é uma contagem de buscas na interface nativa, não um contador arquitetural de instruções aposentadas.

Logs ficam em `build/open/<teste>`. Os logs aprovados desta entrega foram copiados para `reports/open_soc`. As etapas do Verilator, de cada compilação C++ e do link precisam retornar zero antes de executar a simulação.

## Forma de onda

`--trace` gera `build/open/soc_export/trace.vcd`. Abrir com:

```text
gtkwave build/open/soc_export/trace.vcd
```

A cópia registrada na entrega está em `reports/open_soc/soc_export.vcd`. Mostrar os sinais de `platform.master` e `platform.fabric`, `command_count`, `instruction_fetches`, `lock_active`, `job_done/error/rejected`, `result_published`, `result_length` e mailbox. A captura contém os valores didáticos dos fixtures; não há chaves reais.

## Recompilar o firmware C

Clang com backend RISC-V e LLD (ou GCC bare-metal RISC-V) é suficiente:

```text
python scripts/build_open_firmware.py --cc clang
```

No Windows, passar o caminho de `clang.exe` se não estiver no PATH. Para GCC, passar por exemplo `--cc riscv32-unknown-elf-gcc`. Em Ubuntu, instalar `clang` e `lld` para a opção Clang. Não usar o GCC nativo x86 para produzir o ELF embarcado.

O script produz `export.elf`, `export.mem`, `bus_fault.elf`, `bus_fault.mem`, mapas e metadados de compilação com SHA-256. Compila RV32I/ILP32 sem libc, sem relaxação e sem dependências do BSP AMD. O programa ocupa aproximadamente 1,3 KiB de segmentos de arquivo no cenário de exportação; os símbolos e mapas de debug tornam o ELF maior que isso.

O ELF é convertido para palavras little-endian da RAM. `.data` já é carregada em sua posição final. RAM não coberta pelos bytes de arquivo começa com `0xA5`; o startup limpa `.bss`, configura GP/SP e chama `main`. O firmware verifica inicialização e exercita stores por byte e meia palavra na pilha, além de acessar o driver.

O programa primeiro envia um ID inexistente, confere rejeição e depois solicita o objeto válido. Em sucesso, grava a mailbox e permanece em loop. Não é um sistema operacional nem um aplicativo do Vitis.

## Correções necessárias encontradas na integração

1. `locked_execution_top` podia ficar em ACQUIRE quando o índice rejeitava um ID antes de produzir uma entrada verificável. Agora encaminha a rejeição precoce e libera o controlador. A sequência “ID inexistente → exportação válida” exercita recuperação.
2. Um erro de leitura de origem podia gerar sinalização duplicada ao cancelar o motor. `object_export_top` agora publica o primeiro erro e suprime os erros adicionais da fase ABORTING. O teste de etiqueta exige um único evento de erro.
3. Foram ajustadas duas construções para portabilidade SystemVerilog: declaração do fio antes do uso em `policy_export` e declaração da variável de tipo estruturado em `object_verifier`. Essas duas mudanças não alteram a função.

## Limites

- CPU RV32I sem caches, MMU/PMP, multiplicação/divisão, instruções comprimidas ou interrupções nesta configuração.
- O canal é AXI4-Lite de uma transação por vez; PROT, bursts e IDs de AXI4 completo não são oferecidos.
- Resposta de erro ou timeout na ponte é fatal para a execução atual. Não há conversão automática para um retorno C; é preciso resetar a plataforma inteira antes de retomar, pois um timeout não cancela transações AXI já aceitas.
- Provisionamento, autoridade e memória do objeto continuam no testbench confiável. Ainda não há um sistema autônomo de boot/provisionamento para placa.
- A publicação ocupa o staging até limpeza privilegiada. A demonstração realiza um único resultado bem-sucedido por inicialização.
- Não há nova janela de leitura de ciphertext pela CPU. O monitor confiável confere os bytes; a CPU observa status/comprimento.
- Não foi realizada síntese, implementação, medição física de frequência ou validação em FPGA. A presente entrega é uma integração funcional por simulação.

O PicoRV32 foi incorporado sem modificações do [repositório oficial](https://github.com/YosysHQ/picorv32), com revisão fixada e licença ISC em `third_party/picorv32`. Veja `docs/THIRD_PARTY.md`.
