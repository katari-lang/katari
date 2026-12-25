// -*- mode: Bluespec; -*-
/// 既定値。実装は、これらを設定で変えられるようにすべきである。時間の単位は秒とする。
module defaults {
  /// トークンの有効期間（exp - iat）。
  pure val TOKEN_LIFETIME = 60
  /// 受信者が受け付ける有効期間の上限。
  pure val TOKEN_LIFETIME_MAXIMUM = 300
  /// 受信者が許す時計のずれ。
  pure val CLOCK_SKEW = 30
  /// HTTP 本文一つの上限（バイト）。直接送信、応答、個々の PATCH に適用する。
  pure val BODY_SIZE_LIMIT = 4194304
  /// 一回の送信で、応答を待つ時間。
  pure val SEND_TIMEOUT = 60
  /// 受信者が、メッセージを受け取ってから応答するまでの時間の上限。
  pure val RESPONSE_TIME_LIMIT = 30
  /// 再送の間隔。full jitter 付きの指数バックオフで、初回の上限が BACKOFF_INITIAL、以後 BACKOFF_FACTOR 倍ずつ伸びる。
  pure val BACKOFF_INITIAL = 1
  pure val BACKOFF_FACTOR = 2
  /// 再送の間隔の上限。
  pure val RESEND_INTERVAL_MAXIMUM = 60
  /// 再送の期限。送り続けることを求められていないリクエストは、これを過ぎたら送らない。
  pure val RESEND_DEADLINE = 86400
  /// 処理済みの応答の保持期間。最後に受け取った時から数える。
  pure val RETENTION = 604800
  /// UUIDv7 で指定する新規作成の受付期間。RPC 応答の保持期間とは独立である。
  pure val CREATION_WINDOW = 86400
  /// 招待トークンの乱数のビット数と、有効期限。
  pure val INVITATION_BITS = 128
  pure val INVITATION_LIFETIME = 604800
  /// 転送途中のデータと、完成した一時コピーを回収するまでの無操作時間。
  pure val UPLOAD_IDLE_LIMIT = 3600
  /// revised・disposed が届かないとき、上の層に知らせるまでの時間。
  pure val STUCK_AFTER = 600

  /// n 回目（1 から数える）の再送の前に待つ時間の上限。実際に待つ時間は、0 からこの値までの間で一様に選ぶ。
  /// 503 に Retry-After があれば、そちらに従う。
  pure def backoffCeiling(attempt: int): int = {
    pure val grown = 1.to(attempt - 1).fold(BACKOFF_INITIAL, (ceiling, _) =>
      if (ceiling >= RESEND_INTERVAL_MAXIMUM) ceiling else ceiling * BACKOFF_FACTOR)
    if (grown > RESEND_INTERVAL_MAXIMUM) RESEND_INTERVAL_MAXIMUM else grown
  }

  /// 設定を変えるときに守る制約。
  pure def satisfiesConstraints(tokenLifetime: int, tokenLifetimeMaximum: int, clockSkew: int, sendTimeout: int, responseTimeLimit: int, resendDeadline: int, retention: int): bool = and {
    tokenLifetime > 0 and tokenLifetime <= tokenLifetimeMaximum and tokenLifetimeMaximum <= TOKEN_LIFETIME_MAXIMUM,
    clockSkew >= 0 and clockSkew <= CLOCK_SKEW,
    responseTimeLimit > 0 and responseTimeLimit <= RESPONSE_TIME_LIMIT,
    sendTimeout > RESPONSE_TIME_LIMIT and sendTimeout <= SEND_TIMEOUT,
    resendDeadline >= 0 and resendDeadline <= RESEND_DEADLINE,
    retention >= RETENTION,
    // 受信者が応答する前に、送信者が待つのをやめない。
    sendTimeout > responseTimeLimit,
    // 送り続けないリクエストが二度処理されない（rpcModel の processedAtMostOnce）。
    retention > resendDeadline + tokenLifetimeMaximum + clockSkew,
    // 結果を受け取った後に処理し直されない（rpcModel の notProcessedAfterDelivery）。
    retention >= sendTimeout + tokenLifetimeMaximum + clockSkew,
  }

  run defaultsSatisfyConstraintsTest =
    assert(satisfiesConstraints(TOKEN_LIFETIME, TOKEN_LIFETIME_MAXIMUM, CLOCK_SKEW, SEND_TIMEOUT, RESPONSE_TIME_LIMIT, RESEND_DEADLINE, RETENTION))

  run independentPeersTest = assert(and {
    satisfiesConstraints(60, 300, 30, 60, 30, 3600, 2 * RETENTION),
    not(satisfiesConstraints(60, 300, 30, 60, 30, 8 * 86400, 10 * 86400)),
    not(satisfiesConstraints(60, 300, 30, 60, 30, 3600, 86400)),
    not(satisfiesConstraints(60, 300, 30, 61, 30, 3600, RETENTION)),
  })

  run backoffTest =
    assert(and {
      backoffCeiling(1) == 1,
      backoffCeiling(2) == 2,
      backoffCeiling(6) == 32,
      backoffCeiling(7) == 60,
      backoffCeiling(20) == 60,
    })
}
