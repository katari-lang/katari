// -*- mode: Bluespec; -*-
/// 分割配送と直接配送が同じ一手を実現することを sink/emit で検査する。
/// 保持期間内の一つの RPC を扱う。時刻と保持期間の関係は rpcModel で検査する。
module transferModel {
  import common.* from "./common"
  import auth.* from "./auth"
  import transfer.* from "./transfer"
  import rpc.* from "./rpc"
  import resource.revokeLocally from "./resource"
  import resource.Issuer from "./resource"
  import standardKinds.* from "./standardKinds"

  const CHECK_LENGTH: bool
  const SHARE_RECORD: bool

  /// JSON の符号化を省き、固定の id・宛先と可変のイベント部分だけで本文を区別する。
  pure val content: Bytes = [10, 11, 12]
  pure val sender = Accepted("bob")
  pure val startStore = create(emptyStore, sender, content.length(), 0)
  type Target = { receiver: Receiver[Bytes, bool], sink: Sink[Bytes] }
  pure val initialTarget: Target = { receiver: { processing: Map(), completed: Map() }, sink: { accepted: [] } }

  /// Ready になった後で初めて RPC と grant の検査に進む。受理と記録は同じ遷移で行う。
  pure def deliver(target: Target, resolved: Resolved, issuer: Issuer, id: int): Target =
    match resolved {
      | Ready(request) => {
          pure val key = (request.sender, id)
          pure val wire = Request({ id: id, payload: request.content })
          pure val admitted: Admitted[Bytes, bool] = admit(target.receiver, request.sender, wire, 0, true, true)
          match admitted.admission {
            | Answer(_) => { ...target, receiver: admitted.receiver }
            | Begin => {
                pure val working = begin(admitted.receiver, key, request.content)
                pure val sent = emit(issuer, target.sink, request.sender, sinkUri, false, true, request.content)
                pure val body = match sent.failure { | Some(code) => Failure(code) | None => Result(true) }
                { receiver: complete(working, key, body, 0), sink: sent.sink }
              }
          }
        }
      | _ => target
    }

  /// 転送中に grant が失効したら拒否する。受理済みなら、失効後も記録を返す。
  run checkOnAdmissionTest = {
    pure val uploaded = patch(startStore, sender, 1, 0, content, 3, 0).store
    pure val request = resolve(uploaded, sender, Staged(1), 3)
    pure val revoked = revokeLocally(exampleIssuer, sinkUri.key)
    pure val accepted = deliver(initialTarget, request, exampleIssuer, 1)
    pure val duplicate = resolve(emptyStore, sender, Inline(content), 3)
    assert(and {
      deliver(initialTarget, request, revoked, 1).sink.accepted == [],
      accepted.sink.accepted == [content],
      deliver(accepted, duplicate, revoked, 1) == accepted,
    })
  }

  /// 同じ値の再送は RPC 層で処理し、新しい要求で届いた値はもう一度渡す。
  run retryAndNewEmitTest = {
    pure val request = resolve(emptyStore, sender, Inline(content), 3)
    pure val first = deliver(initialTarget, request, exampleIssuer, 1)
    pure val retriedOnce = deliver(first, request, exampleIssuer, 1)
    pure val second = deliver(retriedOnce, request, exampleIssuer, 2)
    assert(and {
      first.sink.accepted == [content],
      retriedOnce == first,
      second.sink.accepted == [content, content],
    })
  }

  var store: Store
  var target: Target
  var retried: bool
  var stagedDelivery: bool
  var restartedAfterDelivery: bool

  action init = all {
    store' = startStore, target' = initialTarget,
    retried' = false, stagedDelivery' = false, restartedAfterDelivery' = false,
  }

  action updateStore(updated: Store): bool = all {
    store' = updated, target' = target, retried' = retried,
    stagedDelivery' = stagedDelivery, restartedAfterDelivery' = restartedAfterDelivery,
  }

  /// 応答を失った PATCH は同じ位置に再送されうる。HEAD で確認した位置からも再開できる。
  action upload = {
    nondet position = oneOf(0.to(2))
    nondet count = oneOf(1.to(3 - position))
    val part = content.slice(position, position + count)
    updateStore(patch(store, sender, store.next - 1, position, part, 3, 0).store)
  }

  action submit(source: Source): bool = {
    val location = store.next - 1
    val result = resolve(store, sender, source, 3)
    // 対照では、受信済みの接頭辞だけを上に渡すか、Location ごとに別の RPC として扱う。
    val resolved = if (not(CHECK_LENGTH) and result == Incomplete)
      Ready({ sender: "bob", content: store.uploads.get(location).content }) else result
    val id = if (SHARE_RECORD or source == Inline(content)) 1 else location + 1
    val updated = deliver(target, resolved, exampleIssuer, id)
    all {
      store' = store, target' = updated,
      retried' = (retried or (stagedDelivery and result == Ready({ sender: "bob", content: content }))),
      stagedDelivery' = (stagedDelivery or (source == Staged(location) and target.sink != updated.sink)),
      restartedAfterDelivery' = restartedAfterDelivery,
    }
  }

  action step = any {
    upload,
    // 素直な送信者は応答を失っても HEAD で調べた位置から送る。
    {
      val location = store.next - 1
      val position = match offset(store, sender, location) { | Some(given) => given | None => 0 }
      updateStore(patch(store, sender, location, position, content.slice(position, 3), 3, 0).store)
    },
    submit(Staged(store.next - 1)),
    all { stagedDelivery, submit(Inline(content)) },
    updateStore(discard(store, sender, store.next - 1)),
    updateStore(create(store, sender, content.length(), 0)),
    all {
      store' = store, target' = { ...target, receiver: restart(target.receiver) },
      retried' = retried, stagedDelivery' = stagedDelivery, restartedAfterDelivery' = stagedDelivery,
    },
  }

  val noPartialValue = target.sink.accepted.indices().forall(i => target.sink.accepted[i] == content)
  val atMostOnce = target.sink.accepted.length() <= 1
  val safety = noPartialValue and atMostOnce
  val survivedCleanup = stagedDelivery and store.uploads.keys() == Set() and target.sink.accepted == [content]
}

module transferSound {
  import transferModel(CHECK_LENGTH = true, SHARE_RECORD = true).* from "./transferModel"
}

module transferWithoutLength {
  import transferModel(CHECK_LENGTH = false, SHARE_RECORD = true).* from "./transferModel"
}

module transferWithoutRecord {
  import transferModel(CHECK_LENGTH = true, SHARE_RECORD = false).* from "./transferModel"
}
