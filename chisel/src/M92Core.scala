import chisel3._
import net.gamebub.framework.Core
import net.gamebub.framework.interface._

class M92Core extends Module with Core {
  val m92FramePeriod = 1.0 / 55.0176
  val (displayClockMin, _) = ClocksV0.getClockDisplayHz(m92FramePeriod)

  val io = IO(new Bundle {
    val clocks = new ClocksV0(
      clockSystemHz = 40_000_000,
      clockDisplayHz = displayClockMin,
      clockSpiHz = 200_000_000
    )
    val video = new VideoV0(
      videoWidth = 320,
      videoHeight = 240,
      colorDepthR = 5,
      colorDepthG = 5,
      colorDepthB = 5,
      framePeriod = m92FramePeriod
    )
    val host  = new HostV0()
    val audio = new AudioV0()
    val input = new InputBasicV0()
    val sdram = new SdramV0(chips = 1)
    val sram  = new SramV0()
  })

  bindExtModule("m92_gamebub_top", io)
}
