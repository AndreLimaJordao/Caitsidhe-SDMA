# Demonstrar o Caitsidhe para a professora

Você pode editar um C, compilar e mostrar sua execução no PicoRV32, com dumps antes/depois e pausa por Enter. O programa e o DMA executam em RTL no Icarus; não há um modelo Python calculando o payload no lugar do hardware.

## Preparar a tela

Abra o editor de C de um lado e um PowerShell na raiz do projeto do outro. O modo de apresentação já encontra a toolchain instalada neste workspace. Não precisa regenerar o SpinalHDL quando mudar apenas o C.

Para a demonstração completa:

```powershell
./scripts/demo.ps1 -PassoAPasso
```

Para executar tudo sem pausas:

```powershell
./scripts/demo.ps1
```

O programa editável é `software/examples/live_demo.c`. Ele tem `WORDS` e `INPUT_SEED` no começo; altere um deles, salve e execute novamente para mostrar que os valores foram produzidos pelo novo programa. `WORDS` aceita 1–64 palavras de 32 bits. O script reconstrói a biblioteca, o firmware e o SoC e carrega uma imagem de memória nova a cada execução.

O modo passo a passo espera Enter após cada dump, inclusive o inicial e o final. Rode-o em um terminal interativo, sem redirecionar a entrada. Não há timeout de tempo real enquanto você explica uma pausa; o watchdog de ciclos da simulação continua existindo.

## Roteiro de cinco minutos

| Momento | O que mostrar | O que explicar |
|---|---|---|
| Estado inicial | Privado `dead0000...`, isolado `ca110000...`, destinos `bad0bad0` | A fixture confiável provisionou a RAM antes do Core iniciar |
| Etapa 1 | `public_input`, endereço `0x40000000`, recebe os valores escolhidos no C | O Core consegue escrever a região pública |
| Etapa 2 | `public_output`, endereço `0x40000100`, recebe a cópia | O Core comanda; o Caitsidhe transfere o payload |
| Etapa 3 | `private_output`, endereço `0x40010200`, recebe o XOR | O dado privado foi processado em claro; o resultado continua privado |
| Etapa 4 | `hardware_error=0x00000006`, destino público inalterado e contadores DMA sem avanço | A política bloqueou a cópia privada → pública antes de acessar a RAM |
| Etapa 5 | Load privado retorna zero; contadores de erro viram 1/1; `private_input` permanece igual | O firewall impediu a leitura e a escrita diretas do Core |

Com o valor padrão, a primeira palavra do XOR é:

```text
private_input:  dead0000
public_input:   01020304
XOR privado:   dfaf0304
```

Você pode explicar: “Eu vejo o segredo neste dump porque sou o observador externo da simulação. O programa no Core não consegue lê-lo.” As linhas `[CORE]` vêm do firmware; as linhas `[OBSERVADOR EXTERNO]` vêm do testbench.

O dump mostra os primeiros 32 bytes de cada objeto no terminal. O CSV registra os 256 bytes de cada um dos sete slots em todos os checkpoints. Os labels exibidos são os labels fixos dos slots da configuração de demonstração. Ver bytes num slot não significa que seu objeto já tenha sido publicado como origem válida.

## Escrever um programa curto na hora

Comece com `software/examples/playground.c` e execute:

```powershell
./scripts/demo.ps1 -Source software/examples/playground.c -PassoAPasso
```

Três pequenas alterações mostram comportamentos diferentes:

1. Mude `VALUE`: o dump público passa a mostrar o novo valor, por exemplo `cafebabe`.
2. Troque `DESTINATION` por `DEMO_PRIVATE_DEST`: a cópia passa a aparecer apenas no destino privado; o slot será tratado como PRIVATE nas próximas operações.
3. Use `SOURCE DEMO_PRIVATE_SOURCE` e `DESTINATION DEMO_PUBLIC_DEST`: o programa recebe erro de política 6 e o destino público permanece intacto.

O playground imprime o erro de hardware sem presumir que o job será aceito, para permitir esses experimentos. Ele continua verificando que a API conseguiu submeter, receber e reconhecer a conclusão.

Você também pode criar qualquer arquivo `.c` com `main`:

```powershell
./scripts/demo.ps1 -Source caminho/do/meu_programa.c
```

Inclua `caitsidhe.h` para a biblioteca e `demo_platform.h` para endereços, console e checkpoints da demonstração. Chame `demo_checkpoint(numero)` nos pontos que deseja comparar e retorne 0 ao terminar. Não há libc completa, sistema operacional, entrada textual para o firmware ou depurador GDB nesta versão. O Enter é consumido pelo observador, não pelo programa RISC-V.

Ao usar um C arbitrário, o runner verifica retorno do programa e invariantes gerais de barramento/firewall. As asserções de payload específicas dos cinco testes antigos não são impostas ao seu programa. Para demonstrar conclusões sobre seus próprios cálculos, acrescente asserções no C ou compare os dumps.

## Arquivos para abrir depois

Tudo fica em `sim/build/soc/custom/`:

- `source.c`: cópia exata do programa compilado nessa execução.
- `firmware.elf`, `firmware.bin` e `firmware.map`.
- `run.log`: console e dumps completos da apresentação.
- `memory.csv`: valores por endereço, checkpoint, label e contadores.
- `memory.json`: os mesmos dados estruturados.
- `memory_diff.txt`: somente as palavras que mudaram de uma etapa para outra.

Leia o resumo de diferenças no terminal:

```powershell
Get-Content sim/build/soc/custom/memory_diff.txt
```

Para reprocessar o dump:

```powershell
.venv/Scripts/python.exe sim/soc/memory_report.py sim/build/soc/custom/memory.csv
```

Os snapshots são consistentes: o testbench mantém o clock baixo durante a leitura da porta de probe. Isso é instrumentação de simulação, não uma funcionalidade oferecida pelo SDMA ao Core nem uma medição do desempenho de hardware real. Não existe mapeamento dessa porta no espaço de endereços do Core.

## Ensaiar antes

Execute a demonstração sem pausas e verifique os dumps:

```powershell
./scripts/demo.ps1
.venv/Scripts/python.exe sim/soc/check_live_demo.py
```

O verificador confere os sete snapshots, os resultados reais de COPY/XOR, as caudas preservadas, os contadores e a ausência de mudanças após os dois bloqueios. Ele funciona mesmo se mudar `INPUT_SEED` ou `WORDS`, mantendo as cinco etapas do programa de referência.

O mecanismo de Enter também foi testado com sete linhas de entrada automatizada, produzindo memória e contadores idênticos ao modo sem pausas. Os cinco exemplos anteriores continuam disponíveis em `scripts/sim-core.ps1`.

A arquitetura ainda é um MVP: sem criptografia/desclassificação, identidade por processo ou validação em FPGA. Neste PicoRV32, `SLVERR` é registrado pelo monitor, sem exceções RISC-V de load/store; a IRQ do SDMA existe, mas os exemplos usam polling.
