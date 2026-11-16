package sdma

import spinal.core._
import spinal.lib._
import spinal.lib.bus.amba4.axi._
import spinal.lib.bus.amba4.axilite._

object Taint {
  val Public = 0
  val Private = 1
  val Isolated = 2
}

/** Immutable, trusted provisioning. Handles and policies cannot be changed over AXI-Lite. */
case class ObjectSpec(base: BigInt, capacity: Int, taint: Int,
                      initialLength: Int = 0, initiallyValid: Boolean = false) {
  require(base >= 0 && base % 4 == 0)
  require(capacity > 0 && capacity % 4 == 0)
  require(taint >= 0 && taint <= 2)
  require(initialLength >= 0 && initialLength <= capacity && initialLength % 4 == 0)
}

case class SdmaConfig(
  publicStart: BigInt = BigInt("40000000", 16),
  privateStart: BigInt = BigInt("40010000", 16),
  ramEnd: BigInt = BigInt("40020000", 16), // exclusive; no ambiguity at boundary
  objects: Seq[ObjectSpec] = SdmaConfig.demoObjects
) {
  require(publicStart >= 0 && publicStart < privateStart && privateStart < ramEnd)
  require(ramEnd <= (BigInt(1) << 32))
  require(Seq(publicStart, privateStart, ramEnd).forall(_ % 4 == 0))
  require(objects.size >= 2 && objects.size <= 256)
  for (o <- objects) {
    val end = o.base + o.capacity
    require(o.base >= publicStart && end <= ramEnd, "object outside RAM")
    require(end <= privateStart || o.base >= privateStart, "object crosses partition")
    require(o.taint == Taint.Public || o.base >= privateStart, "secret in public RAM")
  }
  for (i <- objects.indices; j <- 0 until i) {
    val a = objects(i); val b = objects(j)
    require(a.base + a.capacity <= b.base || b.base + b.capacity <= a.base,
      "overlapping objects permit policy aliases")
  }
  val indexWidth = log2Up(objects.size)
  def axi = Axi4Config(addressWidth = 32, dataWidth = 32, idWidth = 1,
    useRegion = false, useQos = false)
  def axil = AxiLite4Config(addressWidth = 8, dataWidth = 32)
}

object SdmaConfig {
  // Example trusted boot image: slot 0 public input, 1 private input, 2 isolated input.
  // The platform MUST initialize those payloads before releasing the SDMA from reset.
  val demoObjects = Seq(
    ObjectSpec(BigInt("40000000", 16), 256, Taint.Public,   256, true),
    ObjectSpec(BigInt("40010000", 16), 256, Taint.Private,  256, true),
    ObjectSpec(BigInt("40010100", 16), 256, Taint.Isolated, 256, true),
    ObjectSpec(BigInt("40000100", 16), 256, Taint.Public),
    ObjectSpec(BigInt("40010200", 16), 256, Taint.Private),
    ObjectSpec(BigInt("40010300", 16), 256, Taint.Isolated),
    ObjectSpec(BigInt("40010400", 16), 256, Taint.Public)
  )
  def handle(index: Int): BigInt = BigInt(0x10000) | index
}

/** AXI-Stream-equivalent internal beat, with mandatory security sideband. */
case class SecureBeat() extends Bundle {
  val data = Bits(32 bits)
  val keep = Bits(4 bits)
  val last = Bool()
  val taint = UInt(2 bits)
}
