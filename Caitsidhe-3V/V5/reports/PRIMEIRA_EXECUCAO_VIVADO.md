# Primeira execução no Vivado instalado

Foi possível iniciar Vivado 2026.1.1 e executar o cenário `axi_lite` até a análise dos três módulos e a elaboração estática. O teste não chegou a executar no XSim.

A etapa de compilação interna do snapshot falhou com `XSIM 43-3409`. Uma repetição diagnóstica com `xelab -mt off -v 2` identificou o executável chamado:

```text
C:/AMDDesignTools/2026.1.1/Vivado/tps/mingw/6.2.0/win64.o/nt/bin/gcc.exe
```

O Windows não conseguiu iniciar esse compilador no ambiente desta sessão. A tentativa direta de consultar sua versão retornou “Realocação Inválida da DLL do Sistema”. Isso não identifica por si só se a causa é a instalação ou uma restrição/interação específica deste ambiente de execução. Não foram substituídas DLLs, alteradas proteções do sistema ou modificada a instalação.

A consulta `get_parts -quiet` também retornou zero dispositivos nesta sessão. Deve ser repetida no Vivado aberto normalmente pelo usuário antes de concluir que falta suporte a dispositivos.

## Próximo teste

Abrir o Vivado pelo menu Iniciar e executar, na Tcl Console:

```tcl
source {C:/Users/andre/Documents/Codex/2026-11-13/pod/outputs/caitsithe/scripts/iniciar_validacao.tcl}
```

O lançador executa `axi_lite`, `axi_export` e `tagged_export`, parando no primeiro erro. Os resultados esperados são as três linhas `REVIEW PASS`. Se o GCC falhar também nessa execução externa, preservar a mensagem para diagnóstico da instalação. Se o catálogo continuar vazio, verificar o suporte a dispositivos em Help > Add Design Tools or Devices ou no AMD Information Center.

Somente após obter um snapshot executável e PASS deve-se considerar concluída a validação RTL no XSim. O Block Design com MicroBlaze V, XSA e ELF continua pendente.
