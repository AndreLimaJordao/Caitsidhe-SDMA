# Caitsidhe — SDMA em SpinalHDL + LiteX

Base de um DMA orientado a objetos, com controle AXI4-Lite, acesso AXI4-Full à RAM e caminho interno de stream isolado do Core. Implementação experimental: compilada e simulada, ainda sem validação em FPGA ou prova formal de segurança.

## O que já funciona

- Um job ativo, execução assíncrona ao software e IRQ de conclusão com ACK explícito.
- COPY e XOR de duas entradas; COPY funciona como bypass da transformação.
- Stream interna `valid/ready`, com dados, `keep`, `last` e taint transportados juntos.
- Três níveis: `PUBLIC < PRIVATE < ISOLATED`. XOR herda o maior nível.
- Tabela estática de objetos definida pelo integrador, em registradores protegidos. O Core fornece handles; não fornece endereços, labels ou políticas.
- Validação de handles, comprimento, publicação da origem, capacidade e destino antes de qualquer acesso à memória.
- Bloqueio de rebaixamento de taint, inclusive para objetos públicos fisicamente na RAM privada.
- Invalidação do destino antes de escrever e publicação após a última resposta AXI bem-sucedida.
- Firewall AXI separado: o Core acessa somente a região pública. Acesso recusado retorna `SLVERR`, com leitura zerada e drenagem de escrita.
- Wrappers LiteX e exemplo de subsistema com firewall antes do árbitro compartilhado com o SDMA.
- SoC de simulação com Core PicoRV32 RV32I executando firmware C real.
- Biblioteca C11, arquivo estático `libcaitsidhe.a` e cinco exemplos executáveis.

## Organização

```text
hw/spinal/sdma/Config.scala        regiões, objetos e formato da stream
hw/spinal/sdma/SdmaTop.scala       controle, COPY/XOR, MM2S, S2MM e guardas
hw/spinal/sdma/CoreFirewall.scala  isolamento do caminho de memória do Core
hw/spinal/sdma/Generate.scala      gerador de Verilog
hw/test/sdma/ConfigChecks.scala    configurações inseguras recusadas
integration/litex_sdma.py          wrappers e conexão com árbitro AXI
integration/check_wrapper.py      elaboração LiteX e conferência dos ports
integration/picorv32_soc.py       Core, mapa MMIO e SoC LiteX de simulação
integration/sim_axi_ram.py        alvo SRAM AXI nativo para a simulação
software/include/caitsidhe.h      API C pública
software/src/caitsidhe.c          driver sem alocação dinâmica
software/examples/               cinco firmwares bare-metal
sim/soc/                         compilação, execução do Core e verificações da RAM
sim/                              testes autoverificáveis do RTL gerado
docs/architecture.md              invariantes, pressupostos e evolução
docs/registers.md                 interface de software e exemplos
generated/                        RTL e wrappers gerados; ignorados no Git
```

## Compilar e testar

Versões: Java 21, sbt 1.10.7, Scala 2.13.14, SpinalHDL 1.12.3, LiteX 2024.12 e Migen 0.9.2. Para os testes RTL, Icarus Verilog 13.0; Python usado na validação: 3.14.

Com sbt, Python e Icarus disponíveis:

```powershell
python -m venv .venv
.venv/Scripts/python -m pip install -r integration/requirements.txt
sbt compile "Test / runMain sdma.ConfigChecks" "runMain sdma.Generate"
.venv/Scripts/python sim/run.py
.venv/Scripts/python integration/check_wrapper.py
```

Também é possível usar o launcher sbt local, que baixa as dependências na primeira execução:

```powershell
./scripts/sbt.ps1 compile 'Test / runMain sdma.ConfigChecks' 'runMain sdma.Generate'
./scripts/check.ps1 -Python ./.venv/Scripts/python.exe -IcarusBin C:/caminho/iverilog/bin
```

No workspace atual, a toolchain local está em `.tools/ucrt64/bin`; seus executáveis dependem das DLLs em `C:/msys64/ucrt64/bin`. Ambas as pastas devem estar no PATH. `.tools` e `.venv` são ferramentas locais, não parte do IP. A versão MSYS2 do Icarus precisou executar fora do sandbox do Codex para iniciar seus processos auxiliares.

## Conectar no LiteX

```python
from integration.litex_sdma import SecureMemorySubsystem

# Dentro de um módulo LiteX:
self.secure_memory = SecureMemorySubsystem(platform)

# self.secure_memory.control: AXI-Lite, endereço local de 8 bits, janela de 256 bytes
# self.secure_memory.core_memory: AXI4 do caminho de RAM do Core, antes do firewall
# self.secure_memory.memory: AXI4 para o controlador da RAM
# self.secure_memory.irq: interrupção de conclusão
```

O integrador conecta essas portas ao SoC real e garante que nenhum caminho alternativo alcance a RAM privada. O árbitro recebe o Core **depois** do firewall e o SDMA diretamente. Configurar apenas o mapa do LiteX não substitui o firewall. O Core deve usar acessos AXI de 32 bits alinhados; o firewall aceita bursts INCR e FIXED de um beat. Outras formas recebem erro. Se necessário, acrescente um adaptador compatível antes do firewall.

O wrapper acima é independente de placa e CPU; não instancia um controlador DDR ou bitstream. O SoC com PicoRV32 é uma integração de referência separada para simulação. Veja o mapa do IP em [docs/registers.md](docs/registers.md).

## Executar um Core com firmware C

O PicoRV32 executa instruções RV32I compiladas com Clang/LLD, acessa o Caitsidhe por MMIO e compartilha a RAM através do firewall. Não é uma emulação de software do Core ou do DMA.

No workspace atual, depois de gerar o RTL:

```powershell
./scripts/sim-core.ps1 -HostCc C:/msys64/ucrt64/bin/gcc.exe
```

O script usa LLVM em `C:/Program Files/LLVM/bin`, Icarus em `.tools/ucrt64/bin` e o Python da `.venv`. Os diretórios podem ser alterados por parâmetros. O compilador nativo `-HostCc` é opcional e habilita os testes unitários da biblioteca C.

Em um ambiente com as ferramentas no PATH:

```sh
python sim/soc/run.py --host-cc gcc
# Apenas um exemplo:
python sim/soc/run.py --example private_xor
```

Os cinco exemplos validam cópia pública, XOR privado, rejeições por taint, execução assíncrona e bloqueio de load/store privado pelo firewall. ELF, binário, `libcaitsidhe.a`, RTL do SoC e logs ficam em `sim/build/soc/`.

O PicoRV32 usado não recebe os códigos de resposta AXI: `SLVERR` é observado por um monitor do SoC, sem exceções RISC-V de acesso à memória. A IRQ é verificada como sinal de conclusão; os exemplos usam polling, com interrupções do Core desabilitadas.

Veja [software/README.md](software/README.md) para a API e [docs/core-simulation.md](docs/core-simulation.md) para a topologia, os resultados e os limites da simulação.

## Demonstracao ao vivo com dumps

```powershell
./scripts/demo.ps1 -PassoAPasso
# Ou edite um programa curto e execute:
./scripts/demo.ps1 -Source software/examples/playground.c -PassoAPasso
```

O modo de apresentação executa o C no Core, espera Enter entre snapshots e mostra endereços/valores das regiões pública e privada. O dump privado pertence ao observador externo da simulação; o Core continua bloqueado. CSV, JSON, diferenças e fonte compilado ficam em `sim/build/soc/custom/`. Veja o [roteiro da apresentação](docs/presentation.md).

## Escopo e próximos passos

Os labels dos slots são fixos e conservadores: um dado público copiado para um slot PRIVATE passa a ser tratado como PRIVATE ao reler esse slot. O MVP não implementa alocação dinâmica, cabeçalhos na RAM, posse por processo, políticas de chaves, criptografia, oráculo ou desclassificação. Não há chamada de software que remova essas restrições.

Os slots de entrada do exemplo representam uma imagem provisionada por uma entidade confiável. **Antes de liberar qualquer reset do SDMA, a plataforma deve inicializar os payloads marcados como válidos.** Isso inclui resets quentes; o Core não pode acionar reset isolado do SDMA. O reset do caminho AXI deve ser coordenado com a memória/interconnect.

A próxima etapa é acrescentar políticas de leitura/escrita por objeto e contexto confiável; depois, alocação/gerações dinâmicas e wrappers de processamento. Criptografia e oráculo entram com regras específicas de liberação, conforme [docs/architecture.md](docs/architecture.md).
