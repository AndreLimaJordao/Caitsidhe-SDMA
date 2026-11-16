ThisBuild / scalaVersion := "2.13.14"
ThisBuild / organization := "org.caitsidhe"
ThisBuild / version := "0.1.0-SNAPSHOT"

val spinalVersion = "1.12.3"
lazy val sdma = (project in file(".")).settings(
  name := "secure-object-dma",
  Compile / scalaSource := baseDirectory.value / "hw" / "spinal",
  Test / scalaSource := baseDirectory.value / "hw" / "test",
  libraryDependencies ++= Seq(
    "com.github.spinalhdl" %% "spinalhdl-core" % spinalVersion,
    "com.github.spinalhdl" %% "spinalhdl-lib" % spinalVersion,
    compilerPlugin("com.github.spinalhdl" %% "spinalhdl-idsl-plugin" % spinalVersion)
  ),
  fork := true
)
