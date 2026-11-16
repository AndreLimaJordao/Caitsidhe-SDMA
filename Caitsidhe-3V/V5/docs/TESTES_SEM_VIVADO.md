# Testar o Caitsithe sem Vivado

> Atualização: a plataforma aberta com PicoRV32 e firmware C foi implementada e validada em Verilator. Consulte `docs/OPEN_RISCV_SOC.md`. O texto abaixo descreve o fluxo inicial; a seção que tratava a CPU aberta como trabalho futuro fica superada por essa entrega.

O RTL próprio e o driver C podem ser testados sem licenças AMD. A integração com o IP MicroBlaze V da AMD permanece fora desse fluxo.

## Caminho inicial: Icarus + GCC + Python

O projeto já possui testbenches para Icarus. O lançador `scripts/test_open.py` usa apenas a biblioteca padrão do Python e roda em Linux ou Windows, sem Bash. Ele exige código de saída zero em compilação e execução e confere o marcador final do cenário. Não aceita como sucesso um binário deixado por um compilador que encerrou com erro.

Em Ubuntu/Debian ou WSL com Ubuntu, instalar as ferramentas no terminal Linux:

```bash
sudo apt update
sudo apt install iverilog gcc python3 gtkwave
```

Em WSL, abrir a cópia existente do projeto:

```bash
cd /mnt/c/Users/andre/Documents/Codex/2026-11-13/pod/outputs/caitsithe
python3 scripts/check_project.py
python3 scripts/test_open.py --test axi_lite --trace
python3 scripts/test_open.py --test axi_export --trace
python3 scripts/test_open.py --test tagged_export --trace
python3 scripts/test_open.py --test driver
```

Alternativamente, copiar/extrair o projeto em um computador Linux da universidade e executar os mesmos comandos a partir da raiz. Instalar/usar o WSL não é necessário se já houver um Linux acessível.

No Windows, com Python, uma instalação funcional do Icarus e GCC:

```powershell
python scripts/test_open.py --test axi_lite --trace --iverilog C:/iverilog/bin/iverilog.exe --vvp C:/iverilog/bin/vvp.exe
python scripts/test_open.py --test driver --cc C:/msys64/ucrt64/bin/gcc.exe
```

A instalação Windows do Icarus testada anteriormente apresentou `0xC0000005`. Se esse erro persistir, usar uma instalação funcional/reinstalada ou executar em Linux. Não ignorar o erro apenas porque apareceu um arquivo VVP. A passagem do mesmo código por outro ambiente também ajuda a separar problemas de ferramenta de problemas RTL.

## Cenários

| Seletor | Evidência |
|---|---|
| `axi_lite` | Handshakes AW/W, backpressure, acessos inválidos e registradores |
| `axi_export` | AXI ligado ao núcleo, ciphertext/tag/nonce esperados e publicação protegida |
| `tagged_export` | Exportação, etiqueta incompatível, rota proibida e payload adulterado |
| `aead` | Cifragem, decifragem e tag inválida |
| `rv32_export` | CPU educacional executando seu programa assembly e acionando o núcleo |
| `driver` | Biblioteca C no computador usando MMIO mock |
| `all` | Todos os cenários acima |

Resultado esperado: `PASS OPEN: <seletor>`. Logs e arquivos gerados ficam em `build/open/<seletor>`. `--timeout` define segundos por processo do simulador; não altera o timeout de polling do driver embarcado.

Com `--trace`, abrir a forma de onda:

```bash
gtkwave build/open/axi_export/trace.vcd
```

Observar canais AXI, `cmd_valid/ready`, `lock_active`, sinais de conclusão, `result_published` e `result_length`. O VCD completo contém internals e valores dos fixtures didáticos, inclusive suas chaves públicas de teste. Não aplicar essa captura indiscriminadamente a dados/chaves reais.

## O que ainda falta para um sistema com firmware C no processador

O teste `driver` executa C no computador, não no processador RTL. O `rv32_export` usa a CPU educacional, que não implementa o conjunto necessário para executar um aplicativo C geral do Vitis. Não somar esses dois resultados e afirmar que o firmware C já executou no hardware.

Para co-simulação completa sem AMD, o próximo trabalho seria integrar uma CPU RISC-V aberta adequada, sua memória de programa, ponte AXI/MMIO, startup e linker script; adaptar a camada de acesso do driver; compilar um ELF com toolchain RISC-V; e observar esse ELF comandar o núcleo. Isso constitui uma nova plataforma, não uma troca automática do IP MicroBlaze V.

Para apresentação agora, descrever como “validação RTL do Caitsithe com mestre AXI de testbench, testes negativos de segurança e testes de contrato da biblioteca C”. Reservar a afirmação “executando no MicroBlaze V” para a validação AMD posterior.

## Alternativa Verilator

Verilator também simula Verilog/SystemVerilog compilando o modelo para C++. Pode ser uma segunda ferramenta de lint e simulação. Este pacote ainda não teve seus testbenches adaptados/verificados nesse fluxo; não há alegação de execução Verilator concluída.

Referências: [Icarus — instalação](https://steveicarus.github.io/iverilog/usage/installation.html), [Verilator — visão geral](https://verilator.org/guide/latest/overview.html).
