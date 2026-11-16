# Componentes de terceiros

## PicoRV32

- Projeto: [YosysHQ/PicoRV32](https://github.com/YosysHQ/picorv32).
- Revisão fixada: `ef203c2b0a3fb793280f5114941416c425c5b461`.
- Fonte: [picorv32.v nessa revisão](https://github.com/YosysHQ/picorv32/blob/ef203c2b0a3fb793280f5114941416c425c5b461/picorv32.v).
- SHA-256 do arquivo: `0836050971b3c6cdd28ac3b1e5719a67fb645161912bef1e472e63995ceb0622`.
- Arquivo incorporado sem modificações em `third_party/picorv32/picorv32.v`.
- Licença ISC e aviso de copyright preservados no fonte e em `third_party/picorv32/COPYING`.

A plataforma usa o módulo `picorv32` com sua interface nativa. A ponte AXI4-Lite nesta entrega é `picorv32_axi_master`, que também observa as respostas de erro do barramento; não é o wrapper `picorv32_axi` do upstream.

## Ferramentas de verificação

Verilator e os compiladores são ferramentas externas, não estão embutidos no ZIP. A validação usou Verilator 5.054, distribuído pelo [MSYS2 UCRT64](https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-verilator), e G++ 16.2.0. O pacote Verilator baixado para o diretório de trabalho teve SHA-256 `1f2f5b3b7910122e43a9e770b55b1758e6bf597f83d4ad237d075ec7b1661102`, conforme o catálogo oficial.

O firmware foi compilado com Clang/LLD 22.1.8. Os comandos exatos e hashes dos ELF/imagens estão em `firmware/open_riscv/images/*.json`.
