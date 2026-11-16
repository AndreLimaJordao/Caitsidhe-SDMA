package sdma

import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axi._
import spinal.lib.bus.amba4.axilite._

/** One job, one memory transaction at a time; COPY and two-input XOR. No declassification. */
class SdmaTop(cfg: SdmaConfig) extends Component {
  val io = new Bundle {
    val ctrl = slave(AxiLite4(cfg.axil))
    val mem = master(Axi4(cfg.axi))
    val irq = out Bool()
  }

  object State extends SpinalEnum { val Idle, Validate, ReadA, WaitA, ReadB, WaitB,
    Push, Write, WaitWrite = newElement() }
  val state = Reg(State()) init State.Idle
  val busy = state =/= State.Idle
  val done = RegInit(False)
  val error = Reg(UInt(8 bits)) init 0
  io.irq := done

  // Staging registers are mutable. An accepted START snapshots them into a job.
  val srcA = Reg(UInt(32 bits)) init 0
  val srcB = Reg(UInt(32 bits)) init 0
  val dst = Reg(UInt(32 bits)) init 0
  val length = Reg(UInt(32 bits)) init 0
  val opcode = Reg(UInt(32 bits)) init 0
  val cookie = Reg(Bits(32 bits)) init 0
  val jA = Reg(UInt(32 bits)) init 0
  val jB = Reg(UInt(32 bits)) init 0
  val jD = Reg(UInt(32 bits)) init 0
  val jLen = Reg(UInt(32 bits)) init 0
  val jOp = Reg(UInt(32 bits)) init 0
  val completedCookie = Reg(Bits(32 bits)) init 0

  val bases = Vec(cfg.objects.map(o => U(o.base, 32 bits)))
  val capacities = Vec(cfg.objects.map(o => U(o.capacity, 32 bits)))
  val labels = Vec(cfg.objects.map(o => U(o.taint, 2 bits)))
  val validObjects = Vec(cfg.objects.map(o => Reg(Bool()) init Bool(o.initiallyValid)))
  val objectLengths = Vec(cfg.objects.map(o => Reg(UInt(32 bits)) init o.initialLength))
  val ai = jA(cfg.indexWidth-1 downto 0)
  val bi = jB(cfg.indexWidth-1 downto 0)
  val di = jD(cfg.indexWidth-1 downto 0)
  def goodHandle(h: UInt): Bool = h >= U(0x10000, 32 bits) &&
    h < U(0x10000 + cfg.objects.size, 32 bits)

  val resultTaint = UInt(2 bits)
  resultTaint := labels(ai)
  when(jOp === 1 && labels(bi) > labels(ai)) { resultTaint := labels(bi) }

  // Independent AW and W capture. No assumed timing relationship between AXI-Lite channels.
  val awPending = RegInit(False)
  val wPending = RegInit(False)
  val awAddr = Reg(UInt(8 bits)) init 0
  val wData = Reg(Bits(32 bits)) init 0
  val wStrb = Reg(Bits(4 bits)) init 0
  val bValid = RegInit(False)
  val bResp = Reg(Bits(2 bits)) init 0
  io.ctrl.aw.ready := !awPending && !bValid
  io.ctrl.w.ready := !wPending && !bValid
  when(io.ctrl.aw.fire) { awPending := True; awAddr := io.ctrl.aw.addr }
  when(io.ctrl.w.fire) { wPending := True; wData := io.ctrl.w.data; wStrb := io.ctrl.w.strb }
  io.ctrl.b.valid := bValid
  io.ctrl.b.resp := bResp
  when(io.ctrl.b.fire) { bValid := False }
  def writeBytes(reg: Bits): Unit = {
    for (i <- 0 until 4) when(wStrb(i)) { reg(i*8+7 downto i*8) := wData(i*8+7 downto i*8) }
  }
  def writeUInt(reg: UInt): Unit = {
    for (i <- 0 until 4) when(wStrb(i)) { reg(i*8+7 downto i*8) := wData(i*8+7 downto i*8).asUInt }
  }
  when(awPending && wPending && !bValid) {
    awPending := False; wPending := False; bValid := True; bResp := B"00"
    switch(awAddr) {
      is(0x00) {
        when(wStrb(0)) {
          when(wData(0)) {
            when(!busy && !done) {
              jA := srcA; jB := srcB; jD := dst; jLen := length; jOp := opcode
              completedCookie := cookie; error := 0; state := State.Validate
            } otherwise { bResp := B"10" }
          } elsewhen(wData(1)) {
            when(!busy) { done := False; error := 0 } otherwise { bResp := B"10" }
          }
        }
      }
      is(0x10) { writeUInt(srcA) }
      is(0x14) { writeUInt(srcB) }
      is(0x18) { writeUInt(dst) }
      is(0x1c) { writeUInt(length) }
      is(0x20) { writeUInt(opcode) }
      is(0x24) { writeBytes(cookie) }
      default { bResp := B"10" }
    }
  }

  val rValid = RegInit(False)
  val rData = Reg(Bits(32 bits)) init 0
  val rResp = Reg(Bits(2 bits)) init 0
  io.ctrl.ar.ready := !rValid
  io.ctrl.r.valid := rValid
  io.ctrl.r.data := rData
  io.ctrl.r.resp := rResp
  when(io.ctrl.r.fire) { rValid := False }
  when(io.ctrl.ar.fire) {
    rValid := True; rData := 0; rResp := B"00"
    switch(io.ctrl.ar.addr) {
      is(0x00) { rData := 0 }
      is(0x04) { rData(0) := busy; rData(1) := done; rData(15 downto 8) := error.asBits }
      is(0x08) { rData := B(0x00010000L, 32 bits) }
      is(0x0c) { rData := completedCookie }
      is(0x10) { rData := srcA.asBits }
      is(0x14) { rData := srcB.asBits }
      is(0x18) { rData := dst.asBits }
      is(0x1c) { rData := length.asBits }
      is(0x20) { rData := opcode.asBits }
      is(0x24) { rData := cookie }
      default { rResp := B"10" }
    }
  }

  val readAddrA = Reg(UInt(32 bits)) init 0
  val readAddrB = Reg(UInt(32 bits)) init 0
  val writeAddr = Reg(UInt(32 bits)) init 0
  val remaining = Reg(UInt(32 bits)) init 0
  val aData = Reg(Bits(32 bits)) init 0
  val bData = Reg(Bits(32 bits)) init 0
  val jobTaint = Reg(UInt(2 bits)) init 0

  val mm2s = Stream(SecureBeat())
  mm2s.valid := state === State.Push
  mm2s.data := aData
  when(jOp === 1) { mm2s.data := aData ^ bData }
  mm2s.keep := B"1111"
  mm2s.last := remaining === 4
  mm2s.taint := jobTaint
  val s2mm = mm2s.m2sPipe() // payload AND security label are buffered together
  val outData = Reg(Bits(32 bits)) init 0
  val outLast = RegInit(False)
  val awSent = RegInit(False)
  val wSent = RegInit(False)
  s2mm.ready := state === State.Write && !awSent && !wSent

  io.mem.ar.valid := state === State.ReadA || state === State.ReadB
  io.mem.ar.addr := readAddrA
  when(state === State.ReadB) { io.mem.ar.addr := readAddrB }
  io.mem.ar.id := 0; io.mem.ar.len := 0; io.mem.ar.size := 2
  io.mem.ar.burst := B"01"; io.mem.ar.lock := 0; io.mem.ar.cache := 0; io.mem.ar.prot := 0
  io.mem.r.ready := state === State.WaitA || state === State.WaitB
  io.mem.aw.valid := state === State.WaitWrite && !awSent
  io.mem.aw.addr := writeAddr
  io.mem.aw.id := 0; io.mem.aw.len := 0; io.mem.aw.size := 2
  io.mem.aw.burst := B"01"; io.mem.aw.lock := 0; io.mem.aw.cache := 0; io.mem.aw.prot := 0
  io.mem.w.valid := state === State.WaitWrite && !wSent
  io.mem.w.data := outData; io.mem.w.strb := B"1111"; io.mem.w.last := True
  io.mem.b.ready := state === State.WaitWrite && awSent && wSent
  when(io.mem.aw.fire) { awSent := True }
  when(io.mem.w.fire) { wSent := True }

  def finish(code: Int): Unit = { error := code; done := True; state := State.Idle }
  switch(state) {
    is(State.Validate) {
      when(!goodHandle(jA) || !goodHandle(jD) || (jOp === 1 && !goodHandle(jB))) {
        finish(1)
      } elsewhen(jOp > 1) { finish(2)
      } elsewhen(!validObjects(ai) || (jOp === 1 && !validObjects(bi))) { finish(4)
      } elsewhen(jLen === 0 || jLen(1 downto 0) =/= 0 ||
        jLen > objectLengths(ai) || jLen > capacities(di) ||
        (jOp === 1 && jLen > objectLengths(bi))) { finish(3)
      } elsewhen(jD === jA || (jOp === 1 && jD === jB)) { finish(5)
      } elsewhen(resultTaint > labels(di)) { finish(6)
      } otherwise {
        validObjects(di) := False // no partially-written object is readable by another job
        readAddrA := bases(ai); readAddrB := bases(bi); writeAddr := bases(di)
        remaining := jLen; jobTaint := resultTaint; state := State.ReadA
      }
    }
    is(State.ReadA) { when(io.mem.ar.fire) { state := State.WaitA } }
    is(State.WaitA) {
      when(io.mem.r.fire) {
        when(io.mem.r.resp =/= B"00" || !io.mem.r.last || io.mem.r.id =/= 0) { finish(7) } otherwise {
          aData := io.mem.r.data
          when(jOp === 1) { state := State.ReadB } otherwise { state := State.Push }
        }
      }
    }
    is(State.ReadB) { when(io.mem.ar.fire) { state := State.WaitB } }
    is(State.WaitB) {
      when(io.mem.r.fire) {
        when(io.mem.r.resp =/= B"00" || !io.mem.r.last || io.mem.r.id =/= 0) { finish(7) } otherwise { bData := io.mem.r.data; state := State.Push }
      }
    }
    is(State.Push) { when(mm2s.fire) { awSent := False; wSent := False; state := State.Write } }
    is(State.Write) {
      when(s2mm.fire) {
        // Second guard at the sink, BEFORE either AW or W can be emitted.
        when(s2mm.taint > labels(di) ||
          (s2mm.taint =/= Taint.Public && writeAddr < U(cfg.privateStart, 32 bits))) {
          finish(6)
        } otherwise {
          outData := s2mm.data; outLast := s2mm.last; state := State.WaitWrite
        }
      }
    }
    is(State.WaitWrite) {
      when(io.mem.b.fire) {
        when(io.mem.b.resp =/= B"00" || io.mem.b.id =/= 0) { finish(8) } elsewhen(outLast) {
          validObjects(di) := True; objectLengths(di) := jLen; finish(0)
        } otherwise {
          readAddrA := readAddrA + 4; readAddrB := readAddrB + 4
          writeAddr := writeAddr + 4; remaining := remaining - 4; state := State.ReadA
        }
      }
    }
  }
}
