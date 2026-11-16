package sdma

import spinal.core._

object Generate extends App {
  val cfg = SdmaConfig()
  val spinal = SpinalConfig(targetDirectory = "generated", defaultConfigForClockDomains =
    ClockDomainConfig(resetKind = SYNC, resetActiveLevel = HIGH))
  spinal.generateVerilog(new SdmaTop(cfg))
  spinal.generateVerilog(new CoreFirewall(cfg))
}
