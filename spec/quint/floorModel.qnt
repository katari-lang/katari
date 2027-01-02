// -*- mode: Bluespec; -*-
/// Grant と Instance に共通の受付下限。任意の非負時刻で進め、巻き戻しも許す。
module floorModel {
  import common.* from "./common"
  import lifetime.* from "./lifetime"

  const KEEP_FLOOR: bool
  var latest: int
  var observed: int
  var floorTime: int

  action init = all { latest' = 0, observed' = 0, floorTime' = 0 }
  action step = {
    nondet reading = Nat.oneOf()
    val before = { now: observed, floorTime: if (KEEP_FLOOR) floorTime else 0 }
    all {
      latest' = maximum(latest, reading),
      observed' = reading,
      floorTime' = advance(before, reading).floorTime,
    }
  }
  val exactFloor = and {
    latest.in(Nat), observed.in(Nat), floorTime.in(Nat),
    observed <= latest,
    floorTime == maximum(0, latest - WINDOW_MILLIS),
  }
}
module floorSound {
  import floorModel(KEEP_FLOOR = true).* from "./floorModel"
}
module floorWithoutMemory {
  import floorModel(KEEP_FLOOR = false).* from "./floorModel"
}
