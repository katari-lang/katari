// -*- mode: Bluespec; -*-
/// 恒久的な配送拒否のあと、後始末を同じ ID と本文で再開できるか。
module deliveryModel {
  import auth.* from "./auth"
  import rpc.* from "./rpc"
  import defaults.* from "./defaults"
  const KEEP_REQUEST: bool
  const SHARE_LIMITS: bool
  pure val cleanup = { ...exampleEntry, persistent: true }
  var entry: Entry[str, str]
  var refused: bool
  var repaired: bool
  var admittedAgain: bool

  action init = all {
    entry' = cleanup, refused' = false, repaired' = false, admittedAgain' = false,
  }

  // 選択肢にも結果型を明示し、Apalache への変換で型変数が残らないようにする。
  pure val refusals: Set[Reply[str]] = Set(UnsupportedMediaType, UploadTooLarge)
  action refuse = {
    nondet error = oneOf(refusals)
    val result = react(entry, error)
    all {
      entry.status == Pending,
      entry' = match result {
        | Resend => entry
        | Conclude(status) => { ...entry, status: if (KEEP_REQUEST) status else Failed(MediaTypeRefused) }
      },
      refused' = true, repaired' = false, admittedAgain' = admittedAgain,
    }
  }

  action repair = all {
    refused,
    entry' = resume(entry), refused' = false, repaired' = true, admittedAgain' = admittedAgain,
  }

  /// 送信側だけが長い再送期間を使う場合を含める。
  action delayedRetry = {
    nondet delay = oneOf(Set(RESEND_DEADLINE, RETENTION + 1))
    nondet deadline = oneOf(Set(RESEND_DEADLINE, RETENTION + RESEND_DEADLINE))
    val allowed = not(SHARE_LIMITS) or satisfiesConstraints(60, 300, 30, 60, 30, deadline, 2 * RETENTION)
    val key = ("alice", exampleEntry.id)
    val recorded = complete(begin(emptyReceiver, key, exampleEntry.payload), key, Result("ok"), 0)
    val request = Request({ id: exampleEntry.id, payload: exampleEntry.payload })
    val replay = admit(forget(recorded, delay, RETENTION), "alice", request, delay, true, true)
    all {
      entry' = entry, refused' = refused, repaired' = repaired,
      admittedAgain' = (allowed and maySend(exampleEntry, delay, deadline) and replay.admission == Begin),
    }
  }
  action step = any { refuse, repair, delayedRetry }
  val safety = and {
    not(admittedAgain),
    not(refused) or (not(maySend(entry, 0, 1)) and resume(entry) == cleanup),
    not(repaired) or entry == cleanup,
  }
}
module deliverySound {
  import deliveryModel(KEEP_REQUEST = true, SHARE_LIMITS = true).* from "./deliveryModel"
}
module deliveryWithoutBlocked {
  import deliveryModel(KEEP_REQUEST = false, SHARE_LIMITS = true).* from "./deliveryModel"
}
module deliveryWithoutLimits {
  import deliveryModel(KEEP_REQUEST = true, SHARE_LIMITS = false).* from "./deliveryModel"
}
