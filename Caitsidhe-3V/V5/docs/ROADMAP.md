# Próximas entregas do Caitsithe

| Entrega | Estado | Critério de aceitação |
|---|---|---|
| Interface AXI4-Lite | Implementada | AW/W independentes, backpressure, erros de acesso, comando e status |
| Driver C | Implementado e testado com MMIO mock | Sucesso, erro, rejeição, limite de polling e falhas de plataforma |
| Plataforma MicroBlaze V | Pendente | Block Design válido com BRAM, AXI, wrapper integrado e XSA |
| Aplicação no processador | Pendente | ELF RISC-V executa e produz acessos AXI observáveis no XSim |
| Validação final do sistema | Pendente | Resultado criptográfico correto, cenários negados e ausência de publicação prematura |

As execuções VVP desta entrega estão em `reports`. O erro interno do compilador Icarus impede classificá-las como builds limpos. Repetir os cenários no XSim antes de concluir a validação Vivado.

O formato SOF1 e o mapa MMIO foram preservados na renomeação. Uma janela de leitura pública de ciphertext e um mecanismo robusto de disponibilidade/timeout do doorbell são extensões futuras.
