// -*- mode: Bluespec; -*-
/// RPC 層。受信者は同じ (Sender, id) を一度だけ処理し、送信者は終わりの応答まで再送する。
///
/// 上の層の処理の中身と結果は型引数（payload: p、result: r）とし、この層は解釈しない。
module rpc {
  import common.* from "./common"
  import auth.* from "./auth"

  pure val PARSE_ERROR = -32700
  pure val INVALID_REQUEST = -32600
  pure val INTERNAL_ERROR = -32603
  pure val IN_PROGRESS = 1001
  pure val ID_REUSED = 1002
  pure val EXTENSION_ERROR = 2000
  pure val TRANSIENT_ERROR = 2001

  /// JSON-RPC の応答の中身。
  type Body[r] = Result(r) | Failure(int)

  /// 直接配送の本文または transfer.resolve の Ready から得た、完全な JSON-RPC リクエスト。
  type Wire[p] = Unparseable | NotRequest | Request({ id: int, payload: p })

  // ---- 受信者 ----

  type Key = (Did, int)

  type Record[p, r] = {
    payload: p,
    body: Body[r],
    // 処理を確定させた時刻か、その後に同じリクエストを最後に受け取った時刻。保持期間はここから数える。
    lastSeenAt: int,
  }

  type Receiver[p, r] = {
    // 処理の途中のリクエスト。再起動で失われる。
    processing: Key -> p,
    // 処理済みのリクエストと、そのときの応答。処理の確定と同時に書く。
    completed: Key -> Record[p, r],
  }

  /// 届いたリクエストを、すぐに答えるか、新しく処理を始めるかに分ける。
  type Admission[r] = Answer(Body[r]) | Begin

  type Admitted[p, r] = { receiver: Receiver[p, r], admission: Admission[r] }

  /// 処理済みのリクエストをもう一度受け取ったら、記録の保持期間をその時点から数え直す。
  /// 送信者が結果を受け取った後に遅れて届く写しを、記録が残っている間に受けるためである。
  pure def admit(receiver: Receiver[p, r], sender: Did, wire: Wire[p], now: int, compares: bool, refreshes: bool): Admitted[p, r] =
    match wire {
      | Unparseable => { receiver: receiver, admission: Answer(Failure(PARSE_ERROR)) }
      | NotRequest => { receiver: receiver, admission: Answer(Failure(INVALID_REQUEST)) }
      | Request(request) => {
          pure val key = (sender, request.id)
          if (receiver.processing.has(key)) { receiver: receiver, admission: Answer(Failure(IN_PROGRESS)) }
          else match receiver.completed.lookup(key) {
            | Some(record) =>
                if (compares and record.payload != request.payload) { receiver: receiver, admission: Answer(Failure(ID_REUSED)) }
                else {
                  receiver:
                    if (refreshes) { ...receiver, completed: receiver.completed.set(key, { ...record, lastSeenAt: now }) }
                    else receiver,
                  admission: Answer(record.body),
                }
            | None => { receiver: receiver, admission: Begin }
          }
        }
    }

  pure def begin(receiver: Receiver[p, r], key: Key, payload: p): Receiver[p, r] =
    { ...receiver, processing: receiver.processing.put(key, payload) }

  /// 上の層の処理の結果。
  type Outcome[r] = Succeeded(r) | Rejected(int) | Transient | Defect

  pure def bodyOf(outcome: Outcome[r]): Body[r] =
    match outcome {
      | Succeeded(result) => Result(result)
      | Rejected(code) => Failure(code)
      | Transient => Failure(TRANSIENT_ERROR)
      | Defect => Failure(INTERNAL_ERROR)
    }

  /// 送信者に再送させる応答。記録せず、処理も確定させない。
  pure def asksResend(body: Body[r]): bool =
    match body {
      | Result(_) => false
      | Failure(code) => Set(IN_PROGRESS, TRANSIENT_ERROR, INTERNAL_ERROR).contains(code)
    }

  /// 処理を終える。再送させる応答でなければ、応答を記録する（上の層の状態の確定と同時）。
  pure def complete(receiver: Receiver[p, r], key: Key, body: Body[r], now: int): Receiver[p, r] = {
    processing: receiver.processing.without(key),
    completed:
      if (asksResend(body)) receiver.completed
      else receiver.completed.put(key, { payload: receiver.processing.get(key), body: body, lastSeenAt: now }),
  }

  /// 再起動。処理の途中だったリクエストは、処理していないものになる。
  pure def restart(receiver: Receiver[p, r]): Receiver[p, r] =
    { ...receiver, processing: Map() }

  /// 保持期間を過ぎた記録を忘れる。
  pure def forget(receiver: Receiver[p, r], now: int, retention: int): Receiver[p, r] = {
    pure val kept = receiver.completed.keys().filter(key => now - receiver.completed.get(key).lastSeenAt <= retention)
    { ...receiver, completed: kept.mapBy(key => receiver.completed.get(key)) }
  }

  // ---- 送信者 ----

  /// 一回の送信に返ってきたもの。
  type Reply[r] =
    | Refusal(AuthError)
    | UnsupportedMediaType
    // transfer.after413 が ExceedsCapacity を返した場合だけ RPC 層に届く。
    | UploadTooLarge
    | OtherHttpError
    | UnknownId(int)
    | Undecodable
    | Response({ id: int, body: Body[r] })

  type FailureReason = RefusedBy(AuthError) | MediaTypeRefused | CapacityRefused | ProtocolError(int) | Expired

  type Status[r] = Pending | Delivered(Body[r]) | Failed(FailureReason) | Blocked(FailureReason)

  type Entry[p, r] = {
    receiver: Did,
    id: int,
    payload: p,
    createdAt: int,
    // 冪等なメソッドで、上の層が再送の期限を過ぎても送り続けることを求めている。
    persistent: bool,
    status: Status[r],
  }

  type Reaction[r] = Resend | Conclude(Status[r])

  /// RPC 層そのものが返す、終わりのエラー。リクエストが壊れているか、id を使い回している。
  pure def isProtocolError(code: int): bool = Set(PARSE_ERROR, INVALID_REQUEST, ID_REUSED).contains(code)

  /// 恒久的な配送拒否でも後始末の義務は残す。再開時は同じ ID と本文を使う。
  pure def stopDelivery(entry: Entry[p, r], reason: FailureReason): Reaction[r] =
    if (entry.persistent) Conclude(Blocked(reason)) else Conclude(Failed(reason))

  pure def resume(entry: Entry[p, r]): Entry[p, r] =
    match entry.status {
      | Blocked(_) => { ...entry, status: Pending }
      | _ => entry
    }

  pure def react(entry: Entry[p, r], reply: Reply[r]): Reaction[r] =
    match reply {
      | Undecodable => Resend
      | UnknownId(code) =>
          if (Set(PARSE_ERROR, INVALID_REQUEST).contains(code)) stopDelivery(entry, ProtocolError(code))
          else Resend
      | Response(response) =>
          if (response.id != entry.id) Resend
          else if (asksResend(response.body)) Resend
          else match response.body {
            | Result(_) => Conclude(Delivered(response.body))
            | Failure(code) =>
                if (isProtocolError(code)) stopDelivery(entry, ProtocolError(code))
                else Conclude(Delivered(response.body))
          }
      | Refusal(error) =>
          match error {
            | Stale => Resend
            | Unavailable => Resend
            | _ => stopDelivery(entry, RefusedBy(error))
          }
      | UnsupportedMediaType => stopDelivery(entry, MediaTypeRefused)
      | UploadTooLarge => stopDelivery(entry, CapacityRefused)
      | OtherHttpError => Resend
    }

  /// 一回の送信への応答は、送ってからタイムアウトまでの間に届いたものだけを受け取る。
  pure def awaitsReply(sentAt: int, now: int, timeout: int): bool = now - sentAt <= timeout

  /// 再送の期限を過ぎたら、送り続けることを求められたもの以外は送らない。
  pure def maySend(entry: Entry[p, r], now: int, deadline: int): bool =
    entry.status == Pending and (entry.persistent or now - entry.createdAt <= deadline)

  // ---- 検査 ----

  pure val emptyReceiver: Receiver[str, str] = { processing: Map(), completed: Map() }

  pure val exampleEntry: Entry[str, str] =
    { receiver: "carol", id: 1, payload: "x", createdAt: 0, persistent: false, status: Pending }

  run answersInProgressWhileProcessingTest =
    assert(admit(begin(emptyReceiver, ("alice", 1), "x"), "alice", Request({ id: 1, payload: "x" }), 0, false, true).admission
      == Answer(Failure(IN_PROGRESS)))

  run distinguishesSendersTest =
    assert(admit(begin(emptyReceiver, ("alice", 1), "x"), "bob", Request({ id: 1, payload: "x" }), 0, false, true).admission == Begin)

  run replaysRecordedResponseTest = {
    pure val receiver = complete(begin(emptyReceiver, ("alice", 1), "x"), ("alice", 1), Result("ok"), 0)
    assert(and {
      admit(receiver, "alice", Request({ id: 1, payload: "x" }), 0, true, true).admission == Answer(Result("ok")),
      admit(receiver, "alice", Request({ id: 1, payload: "y" }), 0, true, true).admission == Answer(Failure(ID_REUSED)),
      admit(receiver, "alice", Request({ id: 1, payload: "y" }), 0, false, true).admission == Answer(Result("ok")),
    })
  }

  run doesNotRecordTransientFailureTest = {
    pure val receiver = complete(begin(emptyReceiver, ("alice", 1), "x"), ("alice", 1), bodyOf(Transient), 0)
    assert(admit(receiver, "alice", Request({ id: 1, payload: "x" }), 0, false, true).admission == Begin)
  }

  run restartDropsProcessingTest =
    assert(admit(restart(begin(emptyReceiver, ("alice", 1), "x")), "alice", Request({ id: 1, payload: "x" }), 0, false, true).admission == Begin)

  /// 記録に当たると保持期間が延び、当たらなければ最初の処理から数えた期限で消える。
  run hitExtendsRetentionTest = {
    pure val request = Request({ id: 1, payload: "x" })
    pure val recorded = complete(begin(emptyReceiver, ("alice", 1), "x"), ("alice", 1), Result("ok"), 0)
    pure val touched = admit(recorded, "alice", request, 3, false, true).receiver
    pure val untouched = admit(recorded, "alice", request, 3, false, false).receiver
    assert(and {
      admit(forget(touched, 4, 3), "alice", request, 4, false, true).admission == Answer(Result("ok")),
      admit(forget(untouched, 4, 3), "alice", request, 4, false, true).admission == Begin,
    })
  }

  run repairDeliveryTest = {
    pure val cleanup = { ...exampleEntry, persistent: true }
    pure val blocked = { ...cleanup, status: Blocked(MediaTypeRefused) }
    assert(and {
      react(cleanup, UnsupportedMediaType) == Conclude(blocked.status),
      not(maySend(blocked, 300, 1)),
      resume(blocked) == cleanup,
      maySend(resume(blocked), 300, 1),
      react(exampleEntry, UnsupportedMediaType) == Conclude(Failed(MediaTypeRefused)),
    })
  }

  run reactsToRepliesTest =
    assert(and {
      react(exampleEntry, Response({ id: 1, body: Failure(IN_PROGRESS) })) == Resend,
      react(exampleEntry, Response({ id: 2, body: Result("ok") })) == Resend,
      react(exampleEntry, Response({ id: 1, body: Result("ok") })) == Conclude(Delivered(Result("ok"))),
      react(exampleEntry, Response({ id: 1, body: Failure(1103) })) == Conclude(Delivered(Failure(1103))),
      react(exampleEntry, Response({ id: 1, body: Failure(ID_REUSED) })) == Conclude(Failed(ProtocolError(ID_REUSED))),
      react(exampleEntry, UnknownId(PARSE_ERROR)) == Conclude(Failed(ProtocolError(PARSE_ERROR))),
      react(exampleEntry, Refusal(Stale)) == Resend,
      react(exampleEntry, Refusal(Unsupported)) == Conclude(Failed(RefusedBy(Unsupported))),
      react(exampleEntry, UploadTooLarge) == Conclude(Failed(CapacityRefused)),
      react({ ...exampleEntry, persistent: true }, UploadTooLarge) == Conclude(Blocked(CapacityRefused)),
      react(exampleEntry, OtherHttpError) == Resend,
    })
}
