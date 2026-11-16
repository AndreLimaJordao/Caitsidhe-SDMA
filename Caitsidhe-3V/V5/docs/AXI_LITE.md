# Interface de controle AXI4-Lite do Caitsithe

```text
mestre AXI → caitsithe_axi_lite → caitsithe_mmio → comando/status → caitsithe_top
```

`caitsithe_axi_lite` e `caitsithe_top` são módulos separados. Um wrapper do sistema deve conectá-los. O teste `tb_caitsithe_axi_export` já faz essa ligação com um mestre AXI de testbench.

| Offset | Acesso | Função |
|---|---|---|
| 0x00 | W | ID do objeto, bits 31:0 |
| 0x04 | W | ID do objeto, bits 63:32 |
| 0x08 | W | Operação; exportação cifrada = 2 |
| 0x0C | W | Destino autorizado |
| 0x10 | W | Doorbell, bit 0 = disparar e limpar status |
| 0x14 | R | Status: done=1, error=2, rejected=4 |
| 0x18 | R | Comprimento publicado ou zero |

Base padrão: `0x40000000`, alinhada a 256 bytes. O parâmetro `BASE_ADDR` é propagado ao MMIO. A janela decodificada tem 256 bytes; somente os offsets acima são válidos.

O periférico captura AW e W separadamente e retém respostas B/R até READY. Há uma escrita pendente e uma leitura pendente; leituras esperam quando há uma escrita capturada ou sua resposta pendente. Não se trata de uma interface de alta vazão.

São aceitas somente escritas alinhadas de 32 bits com WSTRB=1111. Acessos não mapeados, desalinhados, na região errada ou com direção incorreta produzem SLVERR. As portas AXI PROT não estão presentes; sua adaptação e política devem ser definidas no wrapper.

Não existe janela AXI para chaves, provisionamento, plaintext, ciphertext, tag ou nonce. O comprimento não permite ler os bytes. A comparação do resultado é feita por um monitor confiável do testbench.

O doorbell pode bloquear até `cmd_ready`. Um timeout de polling em C não interrompe essa escrita. O status é acumulado até o próximo disparo. Um resultado publicado ocupa o banco até limpeza privilegiada (`trusted_clear`) e scrub; disparar outro comando não limpa esse banco.

Teste no Vivado:

```text
vivado -mode batch -source scripts/vivado_review_xsim.tcl -tclargs axi_lite
vivado -mode batch -source scripts/vivado_review_xsim.tcl -tclargs axi_export
```

No Icarus, o teste de base alternativa usa o parâmetro do top `tb_caitsithe_axi_lite.BASE_ADDR=32'h41000000`. A biblioteca usa MMIO síncrono e ordenado de 32 bits. Veja `firmware/driver/README.md`.
