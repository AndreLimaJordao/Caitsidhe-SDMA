"""Small native AXI SRAM for the single-beat simulation SoC.

Unsupported requests are drained/responded with SLVERR; denied reads have zero data.
Independent read/write paths, stable responses, byte strobes and preserved IDs.
This target is trusted and downstream of the security firewall/arbiter.
"""
from migen import If, Memory, Signal
from litex.gen import LiteXModule
from litex.soc.interconnect.axi import AXIInterface


class SingleBeatAxiRAM(LiteXModule):
    def __init__(self, origin, size, init):
        assert origin % 4 == 0 and size > 0 and size % 4 == 0
        assert origin + size <= 2**32 and len(init) <= size // 4
        self.bus = bus = AXIInterface(data_width=32, address_width=32, id_width=1)
        self.mem = memory = Memory(32, size // 4, init=init, name="object_memory")
        read_port = memory.get_port(async_read=True)
        write_port = memory.get_port(write_capable=True, we_granularity=8)
        self.specials += memory, read_port, write_port

        def allowed(channel):
            return ((channel.addr >= origin) & (channel.addr <= origin + size - 4) &
                    (channel.addr[:2] == 0) & (channel.len == 0) & (channel.size == 2) &
                    ((channel.burst == 0) | (channel.burst == 1)) & (channel.lock == 0))

        r_valid, r_data, r_id, r_resp, r_left = Signal(), Signal(32), Signal(), Signal(2), Signal(8)
        aw_pending, write_allowed, write_bad = Signal(), Signal(), Signal()
        w_addr, w_id, w_left = Signal(32), Signal(), Signal(8)
        b_valid, b_id, b_resp = Signal(), Signal(), Signal(2)
        self.comb += [
            bus.ar.ready.eq(~r_valid),
            read_port.adr.eq((bus.ar.addr - origin) >> 2),
            bus.r.valid.eq(r_valid), bus.r.data.eq(r_data), bus.r.id.eq(r_id),
            bus.r.resp.eq(r_resp), bus.r.last.eq(r_left == 0),
            bus.aw.ready.eq(~aw_pending & ~b_valid),
            bus.w.ready.eq(aw_pending & ~b_valid),
            write_port.adr.eq((w_addr - origin) >> 2), write_port.dat_w.eq(bus.w.data),
            If(bus.w.valid & bus.w.ready & write_allowed & bus.w.last,
                write_port.we.eq(bus.w.strb)),
            bus.b.valid.eq(b_valid), bus.b.id.eq(b_id), bus.b.resp.eq(b_resp),
        ]
        self.sync += [
            If(bus.ar.valid & bus.ar.ready,
                r_valid.eq(1), r_left.eq(bus.ar.len), r_id.eq(bus.ar.id), r_data.eq(0), r_resp.eq(2),
                If(allowed(bus.ar), r_data.eq(read_port.dat_r), r_resp.eq(0))
            ),
            If(bus.r.valid & bus.r.ready,
                If(r_left == 0, r_valid.eq(0)).Else(r_left.eq(r_left - 1))
            ),
            If(bus.aw.valid & bus.aw.ready,
                aw_pending.eq(1), w_addr.eq(bus.aw.addr), w_id.eq(bus.aw.id), w_left.eq(bus.aw.len),
                write_allowed.eq(allowed(bus.aw)), write_bad.eq(~allowed(bus.aw))
            ),
            If(bus.w.valid & bus.w.ready,
                If(bus.w.last != (w_left == 0), write_bad.eq(1)),
                If(w_left == 0,
                    aw_pending.eq(0), b_valid.eq(1), b_id.eq(w_id),
                    b_resp.eq(0), If(write_bad | ~bus.w.last, b_resp.eq(2))
                ).Else(w_left.eq(w_left - 1))
            ),
            If(bus.b.valid & bus.b.ready, b_valid.eq(0)),
        ]
