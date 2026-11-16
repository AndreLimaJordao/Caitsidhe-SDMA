# PicoRV32

Upstream: https://github.com/YosysHQ/picorv32

Pinned revision: `ef203c2b0a3fb793280f5114941416c425c5b461`.

`picorv32.v` is unmodified upstream RTL. License: ISC; see `COPYING` and the source header.

SHA-256 (`picorv32.v`): `0836050971b3c6cdd28ac3b1e5719a67fb645161912bef1e472e63995ceb0622`.

Used only by the simulation SoC. The Caitsidhe IP remains independent of CPU architecture.
The `picorv32_axi` module has no AXI response-code inputs. The simulation SoC separately
monitors SLVERR responses; these do not become standard RISC-V load/store exceptions.
