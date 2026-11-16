# Fluxo sem Vivado — estado observado

Foi adicionado `scripts/test_open.py`, usando Python padrão, Icarus/VVP para RTL e GCC para o teste C de contrato. Ele exige compilação limpa e código de saída zero; para no primeiro erro.

O teste `driver` compilou sem warnings com flags estritas e terminou com `PASS OPEN: driver`.

Uma execução isolada de `axi_lite --trace` compilou com código zero, executou com código zero, produziu VCD e terminou com `PASS OPEN: axi_lite`. Na tentativa seguinte de `--test all --trace`, a compilação do primeiro cenário retornou `3221225477` (`0xC0000005`) e o lançador interrompeu a execução sem tentar rodar o artefato emitido. Portanto, não há aprovação estável da instalação Windows atual nem aprovação do conjunto pelo novo lançador.

Recomendação: repetir o fluxo em uma instalação funcional do Icarus, preferencialmente Linux/Ubuntu, preservando o RTL e os mesmos fixtures. Não é preciso uma licença Vivado para esses testes. O fluxo Linux foi documentado, mas não executado nesta sessão.

O cenário `rv32_export` usa a CPU educacional; o teste `driver` usa MMIO mock no computador. Nenhum deles equivale ao ELF C executando no IP AMD MicroBlaze V. Esse teste completo de processador continua pendente.

O lançador remove artefatos e VCD anteriores antes de compilar cada cenário, para não apresentar resultados antigos como novos após uma falha. Os relatórios históricos da renomeação permanecem separados.
