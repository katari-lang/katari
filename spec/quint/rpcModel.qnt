// -*- mode: Bluespec; -*-
/// RPC 層の検査用のモデル。
///
/// 送信者（alice、bob、mallory）が carol にリクエストを送る。網はリクエストと応答を
/// 落とし、重複させ、入れ替える。carol は任意の時点で再起動し、保持期間を過ぎた記録を忘れる。
/// mallory は carol の Policy に載っていない。
///
///   quint run rpcModel.qnt --main rpcSound --max-steps 30
///   quint run rpcModel.qnt --main rpcShortRetention --max-steps 30 --invariant processedAtMostOnce
///   quint run rpcModel.qnt --main rpcWithoutRefresh --max-steps 30 --invariant notProcessedAfterDelivery
module rpcModel {
  import common.* from "./common"
  import auth.* from "./auth"
  import rpc.* from "./rpc"

  const TOKEN_LIFETIME: int
  const RESEND_DEADLINE: int
  const RETENTION: int
  const SEND_TIMEOUT: int
  /// 受信者は、記録に当たったら保持期間を数え直す。
  const REFRESHES: bool

  pure val RECEIVER = "carol"
  pure val SENDERS = Set("alice", "bob", "mallory")
  pure val IDS = Set(1)
  pure val LAST_TICK = 8

  pure val VERIFIER: Verifier = {
    self: RECEIVER,
    policy: Set("alice", "bob"),
    supported: SENDERS,
    resolvable: SENDERS,
    maximumLifetime: TOKEN_LIFETIME,
    clockSkew: 0,
    version: PROTOCOL_VERSION,
  }

  /// 網の上にある一回の送信。origin は HTTP の接続の出元であり、受信者は信用しない。
  type Packet = { origin: Did, token: Token, wire: Wire[str] }

  var now: int
  var outboxes: Did -> (int -> Entry[str, str])
  var receiver: Receiver[str, str]
  var packets: Set[Packet]
  /// 応答。sentAt は、その応答を生んだ送信を送った時刻である。
  var replies: Set[{ origin: Did, id: int, sentAt: int, reply: Reply[str] }]
  /// 処理の途中のリクエストを運んできた送信を、送った時刻。
  var processingSince: Key -> int
  /// 検査用：carol の上の層が確定させた処理の結果。
  var committed: Key -> List[Body[str]]
  /// 検査用：送信者が結果を受け取った時点での、処理が確定した回数。受け取っていなければ -1。
  var countAtDelivery: Key -> int

  action init = all {
    now' = 0,
    outboxes' = SENDERS.mapBy(_ => Map()),
    receiver' = { processing: Map(), completed: Map() },
    packets' = Set(),
    replies' = Set(),
    processingSince' = Map(),
    committed' = tuples(SENDERS, IDS).mapBy(_ => []),
    countAtDelivery' = tuples(SENDERS, IDS).mapBy(_ => -1),
  }

  action submit(sender: Did, id: int, persistent: bool): bool = all {
    not(outboxes.get(sender).has(id)),
    outboxes' = outboxes.set(sender, outboxes.get(sender).put(id, {
      receiver: RECEIVER, id: id, payload: "work", createdAt: now, persistent: persistent, status: Pending,
    })),
    now' = now, receiver' = receiver, packets' = packets, replies' = replies, committed' = committed,
    processingSince' = processingSince, countAtDelivery' = countAtDelivery,
  }

  action send(sender: Did, id: int): bool = all {
    outboxes.get(sender).has(id),
    maySend(outboxes.get(sender).get(id), now, RESEND_DEADLINE),
    packets' = packets.union(Set({
      origin: sender,
      token: honestToken(sender, RECEIVER, now, TOKEN_LIFETIME, PROTOCOL_VERSION),
      wire: Request({ id: id, payload: "work" }),
    })),
    now' = now, outboxes' = outboxes, receiver' = receiver, replies' = replies, committed' = committed,
    processingSince' = processingSince, countAtDelivery' = countAtDelivery,
  }

  /// 再送の期限を過ぎ、送り続けることも求められていないエントリは、失敗で終わる。
  action expire(sender: Did, id: int): bool = all {
    outboxes.get(sender).has(id),
    outboxes.get(sender).get(id).status == Pending,
    not(maySend(outboxes.get(sender).get(id), now, RESEND_DEADLINE)),
    outboxes' = outboxes.set(sender, outboxes.get(sender).setBy(id, entry => { ...entry, status: Failed(Expired) })),
    now' = now, receiver' = receiver, packets' = packets, replies' = replies, committed' = committed,
    processingSince' = processingSince, countAtDelivery' = countAtDelivery,
  }

  pure def idOf(wire: Wire[str]): int =
    match wire {
      | Request(request) => request.id
      | _ => 0
    }

  action deliver(packet: Packet, available: bool): bool = {
    val verdict = verify({ ...VERIFIER, resolvable: if (available) SENDERS else Set() }, now, packet.token)
    match verdict {
      | Refused(error) => all {
          replies' = replies.union(Set({ origin: packet.origin, id: idOf(packet.wire), sentAt: packet.token.issuedAt, reply: Refusal(error) })),
          receiver' = receiver,
          processingSince' = processingSince,
          now' = now, outboxes' = outboxes, packets' = packets, committed' = committed, countAtDelivery' = countAtDelivery,
        }
      | Accepted(sender) => {
          val admitted = admit(receiver, sender, packet.wire, now, true, REFRESHES)
          match admitted.admission {
            | Answer(body) => all {
                replies' = replies.union(Set({
                  origin: packet.origin, id: idOf(packet.wire), sentAt: packet.token.issuedAt,
                  reply: Response({ id: idOf(packet.wire), body: body }),
                })),
                receiver' = admitted.receiver,
                processingSince' = processingSince,
                now' = now, outboxes' = outboxes, packets' = packets, committed' = committed, countAtDelivery' = countAtDelivery,
              }
            | Begin => all {
                receiver' = begin(admitted.receiver, (sender, idOf(packet.wire)), "work"),
                processingSince' = processingSince.put((sender, idOf(packet.wire)), packet.token.issuedAt),
                replies' = replies,
                now' = now, outboxes' = outboxes, packets' = packets, committed' = committed, countAtDelivery' = countAtDelivery,
              }
          }
        }
    }
  }

  action finish(key: Key, outcome: Outcome[str]): bool = {
    val body = bodyOf(outcome)
    all {
      receiver.processing.has(key),
      receiver' = complete(receiver, key, body, now),
      committed' = if (asksResend(body)) committed else committed.setBy(key, bodies => bodies.append(body)),
      replies' = replies.union(Set({ origin: key._1, id: key._2, sentAt: processingSince.get(key), reply: Response({ id: key._2, body: body }) })),
      processingSince' = processingSince.without(key),
      now' = now, outboxes' = outboxes, packets' = packets, countAtDelivery' = countAtDelivery,
    }
  }

  action restartReceiver = all {
    receiver' = restart(receiver),
    processingSince' = Map(),
    now' = now, outboxes' = outboxes, packets' = packets, replies' = replies, committed' = committed,
    countAtDelivery' = countAtDelivery,
  }

  action forgetExpired = all {
    receiver' = forget(receiver, now, RETENTION),
    now' = now, outboxes' = outboxes, packets' = packets, replies' = replies, committed' = committed,
    processingSince' = processingSince, countAtDelivery' = countAtDelivery,
  }

  action tick = all {
    now < LAST_TICK,
    now' = now + 1,
    outboxes' = outboxes, receiver' = receiver, packets' = packets, replies' = replies, committed' = committed,
    processingSince' = processingSince, countAtDelivery' = countAtDelivery,
  }

  action receiveReply(origin: Did, id: int, sentAt: int, reply: Reply[str]): bool = all {
    outboxes.get(origin).has(id),
    outboxes.get(origin).get(id).status == Pending,
    awaitsReply(sentAt, now, SEND_TIMEOUT),
    match react(outboxes.get(origin).get(id), reply) {
      | Resend => all { outboxes' = outboxes, countAtDelivery' = countAtDelivery }
      | Conclude(status) => all {
          outboxes' = outboxes.set(origin, outboxes.get(origin).setBy(id, entry => { ...entry, status: status })),
          countAtDelivery' = match status {
            | Delivered(_) => countAtDelivery.set((origin, id), committed.get((origin, id)).length())
            | _ => countAtDelivery
          },
        }
    },
    now' = now, receiver' = receiver, packets' = packets, replies' = replies, committed' = committed,
    processingSince' = processingSince,
  }

  action senderStep = {
    nondet sender = oneOf(SENDERS)
    nondet id = oneOf(IDS)
    nondet persistent = oneOf(Set(true, false))
    any { submit(sender, id, persistent), send(sender, id), expire(sender, id) }
  }

  action deliverStep = {
    nondet packet = oneOf(packets)
    nondet available = oneOf(Set(true, true, false))
    deliver(packet, available)
  }

  action finishStep = {
    nondet key = oneOf(receiver.processing.keys())
    nondet outcome = oneOf(Set(Succeeded("done"), Rejected(EXTENSION_ERROR), Transient, Defect))
    finish(key, outcome)
  }

  action replyStep = {
    nondet reply = oneOf(replies)
    receiveReply(reply.origin, reply.id, reply.sentAt, reply.reply)
  }

  action step = any { senderStep, deliverStep, finishStep, replyStep, restartReceiver, forgetExpired, tick }

  // ---- 性質 ----

  val entries: Set[(Did, Entry[str, str])] =
    SENDERS.map(sender => outboxes.get(sender).keys().map(id => (sender, outboxes.get(sender).get(id)))).flatten()

  /// 送り続けることを求めていないリクエストは、高々一度だけ処理される。
  /// 保持期間が「再送の期限 ＋ トークンの有効期間」以上であることに頼る。
  val processedAtMostOnce = entries.forall(pair =>
    pair._2.persistent or committed.get((pair._1, pair._2.id)).length() <= 1)

  /// 送信者が受け取った結果は、受信者が確定させた処理の結果である。
  val deliveredWasCommitted = entries.forall(pair =>
    match pair._2.status {
      | Delivered(body) => committed.get((pair._1, pair._2.id)).select(each => each == body).length() >= 1
      | _ => true
    })

  /// 送信者は、再送を求める応答で送信を終えない。
  val neverConcludesOnResend = entries.forall(pair =>
    match pair._2.status {
      | Delivered(body) => not(asksResend(body))
      | _ => true
    })

  /// Policy にない送信者のリクエストは処理されない。
  val outsidersNeverProcessed = IDS.forall(id => committed.get(("mallory", id)).length() == 0)

  /// 送信者が結果を受け取った後は、そのリクエストは二度と処理されない。送り続けるリクエストにも成り立つ。
  /// 記録に当たったら保持期間を数え直すことと、保持期間が「送信のタイムアウト ＋ トークンの有効期間」以上であることに頼る。
  val notProcessedAfterDelivery = entries.forall(pair => {
    val key = (pair._1, pair._2.id)
    countAtDelivery.get(key) == -1 or committed.get(key).length() == countAtDelivery.get(key)
  })

  val safety = and {
    processedAtMostOnce, deliveredWasCommitted, neverConcludesOnResend, outsidersNeverProcessed, notProcessedAfterDelivery,
  }

  // ---- 到達できることの確認（--observation で使う） ----

  val someDelivered = entries.exists(pair => pair._2.status == Delivered(Result("done")))
  val someBlocked = entries.exists(pair => match pair._2.status { | Blocked(_) => true | _ => false })
  val someExpired = entries.exists(pair => pair._2.status == Failed(Expired))
  val someRefused = entries.exists(pair => pair._2.status == Failed(RefusedBy(Unsupported)))
  val persistentProcessedTwice = entries.exists(pair =>
    pair._2.persistent and committed.get((pair._1, pair._2.id)).length() >= 2)
}

/// 保持期間が条件を満たす設定。
module rpcSound {
  import rpcModel(TOKEN_LIFETIME = 1, RESEND_DEADLINE = 2, RETENTION = 3, SEND_TIMEOUT = 1, REFRESHES = true).* from "./rpcModel"
}

/// 保持期間が条件より一つ短い設定。processedAtMostOnce が破れることを確かめるために置く。
module rpcShortRetention {
  import rpcModel(TOKEN_LIFETIME = 1, RESEND_DEADLINE = 2, RETENTION = 2, SEND_TIMEOUT = 1, REFRESHES = true).* from "./rpcModel"
}

/// 保持期間を最初の処理から数える設定。notProcessedAfterDelivery が破れることを確かめるために置く。
module rpcWithoutRefresh {
  import rpcModel(TOKEN_LIFETIME = 1, RESEND_DEADLINE = 2, RETENTION = 3, SEND_TIMEOUT = 1, REFRESHES = false).* from "./rpcModel"
}
