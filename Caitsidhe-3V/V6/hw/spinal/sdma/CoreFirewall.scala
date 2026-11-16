package sdma

import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axi._

/** Place on EVERY untrusted memory path. IDs/PROT never grant private access.
  * Accepts aligned 32-bit INCR bursts (and single-beat FIXED); denies all other forms.
  * One outstanding read and write, independently. Denied writes drain AWLEN+1 beats;
  * denied reads return ARLEN+1 zero/SLVERR beats. AXI-compliant masters are assumed.
  */
class CoreFirewall(cfg: SdmaConfig) extends Component {
  val io = new Bundle {
    val core = slave(Axi4(cfg.axi))
    val ram = master(Axi4(cfg.axi))
  }
  object RState extends SpinalEnum { val Idle, Address, Data, Denied = newElement() }
  object WState extends SpinalEnum { val Idle, Address, Data, Response, Drain, Denied = newElement() }
  val rs = Reg(RState()) init RState.Idle
  val ws = Reg(WState()) init WState.Idle
  val ar = Reg(cloneOf(io.core.ar.payload))
  val aw = Reg(cloneOf(io.core.aw.payload))
  val rLeft = Reg(UInt(8 bits)) init 0
  val wLeft = Reg(UInt(8 bits)) init 0
  def allowed(addr: UInt, len: UInt, size: UInt, burst: Bits, lock: Bits): Bool = {
    val end = addr.resize(33) + ((len.resize(33) + 1) |<< 2)
    addr >= U(cfg.publicStart, 32 bits) && end <= U(cfg.privateStart, 33 bits) &&
      size === 2 && addr(1 downto 0) === 0 && lock === 0 &&
      (burst === B"01" || (burst === B"00" && len === 0)) &&
      (addr(11 downto 0).resize(13) + ((len.resize(13) + 1) |<< 2)) <= 4096
  }

  io.core.ar.ready := rs === RState.Idle
  io.ram.ar.valid := rs === RState.Address
  io.ram.ar.payload := ar
  io.core.r.valid := False
  io.core.r.data := 0; io.core.r.resp := B"10"; io.core.r.id := ar.id
  io.core.r.last := rLeft === 0
  io.ram.r.ready := False
  when(io.core.ar.fire) {
    ar := io.core.ar.payload; rLeft := io.core.ar.len
    when(allowed(io.core.ar.addr, io.core.ar.len, io.core.ar.size, io.core.ar.burst, io.core.ar.lock)) {
      rs := RState.Address
    } otherwise { rs := RState.Denied }
  }
  when(io.ram.ar.fire) { rs := RState.Data }
  when(rs === RState.Data) {
    io.core.r.valid := io.ram.r.valid; io.core.r.payload := io.ram.r.payload
    io.ram.r.ready := io.core.r.ready
    when(io.core.r.fire && io.core.r.last) { rs := RState.Idle }
  }
  when(rs === RState.Denied) {
    io.core.r.valid := True
    when(io.core.r.fire) {
      when(rLeft === 0) { rs := RState.Idle } otherwise { rLeft := rLeft - 1 }
    }
  }

  io.core.aw.ready := ws === WState.Idle
  io.ram.aw.valid := ws === WState.Address
  io.ram.aw.payload := aw
  io.core.w.ready := False
  io.ram.w.valid := False
  io.ram.w.payload := io.core.w.payload
  io.core.b.valid := False
  io.core.b.id := aw.id; io.core.b.resp := B"10"
  io.ram.b.ready := False
  when(io.core.aw.fire) {
    aw := io.core.aw.payload; wLeft := io.core.aw.len
    when(allowed(io.core.aw.addr, io.core.aw.len, io.core.aw.size, io.core.aw.burst, io.core.aw.lock)) {
      ws := WState.Address
    } otherwise { ws := WState.Drain }
  }
  when(io.ram.aw.fire) { ws := WState.Data }
  when(ws === WState.Data) {
    io.ram.w.valid := io.core.w.valid; io.core.w.ready := io.ram.w.ready
    when(io.core.w.fire) {
      when(wLeft === 0) { ws := WState.Response } otherwise { wLeft := wLeft - 1 }
    }
  }
  when(ws === WState.Response) {
    io.core.b.valid := io.ram.b.valid; io.core.b.payload := io.ram.b.payload
    io.ram.b.ready := io.core.b.ready
    when(io.core.b.fire) { ws := WState.Idle }
  }
  when(ws === WState.Drain) {
    io.core.w.ready := True
    when(io.core.w.fire) {
      when(wLeft === 0) { ws := WState.Denied } otherwise { wLeft := wLeft - 1 }
    }
  }
  when(ws === WState.Denied) {
    io.core.b.valid := True
    when(io.core.b.fire) { ws := WState.Idle }
  }
}
