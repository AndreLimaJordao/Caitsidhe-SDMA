package sdma

/** Configuration must reject physical aliases and illegal storage at elaboration time. */
object ConfigChecks extends App {
  def rejected(body: => Any): Unit = {
    var caught = false
    try body catch { case _: IllegalArgumentException => caught = true }
    assert(caught, "unsafe configuration accepted")
  }
  val c = SdmaConfig()
  assert(c.objects.size == 7)
  assert(SdmaConfig.handle(0) == 0x10000)
  rejected(SdmaConfig(objects = Seq(
    ObjectSpec(BigInt("40000000", 16), 256, Taint.Private), c.objects(1))))
  rejected(SdmaConfig(objects = Seq(c.objects(0), c.objects(0))))
  rejected(SdmaConfig(objects = Seq(
    ObjectSpec(BigInt("4000ff80", 16), 256, Taint.Public), c.objects(2))))
  rejected(SdmaConfig(objects = Seq(
    ObjectSpec(BigInt("fffffff0", 16), 256, Taint.Public), c.objects(2))))
  rejected(ObjectSpec(0, 7, Taint.Public))
  rejected(ObjectSpec(0, 4, 3))
  rejected(ObjectSpec(0, 4, Taint.Public, 8, true))
  println("PASS: configuration rejects aliases, partition crossings, invalid labels and bounds")
}
