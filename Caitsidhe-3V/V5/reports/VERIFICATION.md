# Verificação da renomeação Caitsithe

> Relatório histórico anterior à integração da CPU aberta. A validação atual com builds limpos em Verilator está em `reports/open_soc/VALIDATION.md`. Correções funcionais posteriores são documentadas em `docs/OPEN_RISCV_SOC.md`; a comparação de 105 arquivos abaixo refere-se apenas à etapa de renomeação.

## Resultado

- 105 arquivos de código, scripts, geradores e listas de fontes conferidos contra a transformação determinística de nomes. Não houve alteração de lógica nesses arquivos.
- 118 caminhos de migração verificados; sete fixtures `.mem` preservados byte a byte por SHA-256.
- Biblioteca C compilada com GCC (`-std=c11 -Wall -Wextra -Werror -pedantic`) e testes de contrato aprovados: `driver_tests.log`.
- 26 execuções VVP de testbenches com marcador PASS e código de saída zero, incluindo AXI isolado, base alternativa, AXI integrado, exportação etiquetada e CPU educacional.
- 5 cenários de top sem testbench, usados para elaboração/smoke, emitiram artefatos executáveis. A saída VVP zero desses casos não é teste funcional.

## Ressalva obrigatória da ferramenta

Todas as 31 invocações do compilador Icarus local encerraram com `3221225477` (mesmo valor de 32 bits que `-1073741819`, `0xC0000005`). Os arquivos VVP recém-gerados foram executados separadamente para diagnóstico. Portanto: **não houve build HDL limpo**. Os resultados de runtime são evidência complementar; não substituem nova compilação e execução no Vivado/XSim.

O Vivado foi localizado em `C:/AMDDesignTools/2026.1.1/Vivado`, mas sua tentativa de inicialização neste ambiente retornou “Acesso negado” e não chegou a executar os testes XSim. Isso não demonstra falha dos fontes renomeados. O adaptador C do BSP e o exemplo embarcado também não foram compilados no Vitis.

## Evidências e reprodução

`hdl_results.json` separa código de saída do compilador, presença de artefato, saída VVP e marcador PASS. Os logs por cenário registram os resultados. `rename_equivalence.log` documenta a comparação com os fontes anteriores.

Execute `python scripts/check_project.py` para repetir a auditoria estrutural. Para validação Vivado, use os comandos e seletores do README. Os scripts de regressão não ignoram erro de compilação; corrija a instalação da ferramenta ou use XSim antes de classificar a integração como validada.

Nenhum log histórico foi renomeado e apresentado como execução nova. A pasta anterior e seus ZIPs foram mantidos separadamente.
