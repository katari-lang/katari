// -*- mode: Bluespec; -*-
/// 権限の派生と起動で共有する、新規作成の境界。単位はミリ秒。
module lifetime {
  import common.* from "./common"
  import defaults.* from "./defaults"

  pure val CREATION_EXPIRED = 1003
  pure val ALREADY_CLOSED = 1004
  pure val CLOCK_AHEAD = 2001  // 時計が追いつくまで一時エラー。応答は記録しない。
  pure val WINDOW_MILLIS = CREATION_WINDOW * 1000
  pure val SKEW_MILLIS = CLOCK_SKEW * 1000

  /// Quint では UUIDv7 の時刻と、同時刻に一意な下位部分を整数にまとめる。
  /// 下位部分のビット配置と文字列表現は Schema の担当。
  pure val SUFFIX_SPACE = 1208925819614629174706176
  pure def timestamp(id: int): int = id / SUFFIX_SPACE
  type Clock = { now: int, floorTime: int }
  pure val initialClock: Clock = { now: 0, floorTime: 0 }
  pure def advance(clock: Clock, now: int): Clock =
    { now: now, floorTime: maximum(clock.floorTime, now - WINDOW_MILLIS) }
  pure def freshId(clock: Clock, sequence: int): int = clock.now * SUFFIX_SPACE + sequence
  pure def expired(clock: Clock, id: int): bool = timestamp(id) < clock.floorTime
  pure def ahead(clock: Clock, id: int): bool = timestamp(id) > clock.now + SKEW_MILLIS

  /// 既存の生きた登録の照合を先に済ませ、新規作成のときだけ呼ぶ。
  pure def creationError(clock: Clock, id: int, closed: bool): Option[int] =
    if (closed) Some(ALREADY_CLOSED)
    else if (expired(clock, id)) Some(CREATION_EXPIRED)
    else if (ahead(clock, id)) Some(CLOCK_AHEAD)
    else None

  /// 期限切れは下限だけで拒否できる。未来すぎる終了要求は呼び出し側で拒否する。
  pure def remember(clock: Clock, id: int, closed: Set[k], key: k): Set[k] =
    if (expired(clock, id)) closed else closed.union(Set(key))

  run boundaryTest = {
    pure val after = advance(initialClock, WINDOW_MILLIS + 1)
    assert(and {
      creationError(advance(initialClock, WINDOW_MILLIS), 1, false) == None,
      creationError(advance(after, 0), 1, false) == Some(CREATION_EXPIRED),
      creationError(initialClock, freshId(advance(initialClock, SKEW_MILLIS + 1), 1), false) == Some(CLOCK_AHEAD),
      creationError(initialClock, 1, true) == Some(ALREADY_CLOSED),
    })
  }
}
