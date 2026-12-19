// -*- mode: Bluespec; -*-
/// Component 層の筋書き。網が素直に届ける（落とさず、重複させず、入れ替えない）ときの、代表的な流れを確かめる。
/// 仕様を読むときの例でもある。乱れた網での検査は protocolModel にある。
///
/// 登場するのは、運用者 a と、エンドポイント b・c である。a が b の component を起動し（activation x）、
/// x が c の component を起動する（activation y）。a は自分の sink を x に渡し、x はそれを y に渡す。
module scenarios {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"
  import component.* from "./component"

  type World = Did -> Endpoint

  pure val DIDS = Set("a", "b", "c")

  pure def sinkOf(did: Did): Resource = { issuer: did, kind: "sink", name: "events" }
  pure def componentOf(did: Did): Resource = { issuer: did, kind: "component", name: "main" }
  pure def rootOf(did: Did): GrantUri = { resource: componentOf(did), grant: 1 }

  pure val initial: World = DIDS.mapBy(did => {
    self: did,
    issuer: {
      self: did,
      grants: Map(1 -> {
        holder: "a", target: componentOf(did), derivedFrom: None, ancestors: Set(), label: None, revoked: false,
      }),
      invitations: Map(),
      next: 2,
    },
    rootGrants: if (did == "a") DIDS.map(each => rootOf(each)) else Set(),
    hosted: Map(),
    started: Map(),
    outbox: Map(),
    next: 1,
  })

  // ---- 素直な網と、協力的な上の層 ----

  /// 一つのリクエストを届け、その応答を送信者に返す。
  pure def exchange(world: World, sender: Did, id: int): World = {
    pure val entry = world.get(sender).outbox.get(id)
    pure val handled = handle(world.get(entry.receiver), sender, entry.message, true, true)
    pure val delivered = world.set(entry.receiver, handled.endpoint)
    delivered.setBy(sender, current => receiveAnswer(current, id, handled.answer))
  }

  /// 応答を待っているリクエストを、すべて一度ずつ届ける。
  pure def deliverAll(world: World): World =
    DIDS.fold(world, (outer, did) =>
      world.get(did).outbox.keys().fold(outer, (inner, id) =>
        if (inner.get(did).outbox.get(id).delivery == Pending) exchange(inner, did, id) else inner))

  /// 停止を求められた activation の上の層が、解放処理をすぐに終える。
  pure def tidy(world: World): World =
    DIDS.fold(world, (outer, did) =>
      world.get(did).hosted.keys().fold(outer, (inner, key) => {
        pure val endpoint = inner.get(did)
        if (not(endpoint.hosted.has(key))) inner
        else if (endpoint.hosted.get(key).status != Disposing) inner
        else if (not(endpoint.hosted.get(key).disposeCommitted)) inner.set(did, commitDispose(endpoint, key))
        else if (mayFinishDispose(endpoint, key)) inner.set(did, finishDispose(endpoint, key))
        else inner
      }))

  /// 送るものと片付けるものがなくなるまで進める。
  pure def settle(world: World): World =
    1.to(16).fold(world, (current, _) => tidy(deliverAll(current)))

  // ---- 確かめること ----

  pure def nothingPending(world: World): bool =
    DIDS.forall(did => world.get(did).outbox.keys().forall(id => world.get(did).outbox.get(id).delivery != Pending))

  pure def nothingRunning(world: World): bool =
    DIDS.forall(did => world.get(did).hosted.keys() == Set() and world.get(did).started.keys() == Set())

  /// root grant のほかに、失効していない grant が残っていない。
  pure def nothingLent(world: World): bool =
    DIDS.forall(did => world.get(did).issuer.grants.keys().forall(id => id == 1 or not(isLive(world.get(did).issuer, id))))

  pure def isLiveFor(world: World, grant: GrantUri, holder: Did): bool =
    check(world.get(grant.resource.issuer).issuer, grant, holder) == Passed(grant.resource)

  pure def held(world: World, did: Did, key: ActivationKey): Set[GrantUri] =
    usable(world.get(did).hosted.get(key))

  // ---- 筋書きの部品 ----

  pure val x: ActivationKey = { parent: "a", activation: 1 }

  /// a が、b の component を起動する。自分の sink と、c の component への参照を渡す。
  pure val xStarted: World =
    settle(initial.setBy("a", endpoint =>
      start(endpoint, Set(), rootOf("b"), Set(Own(sinkOf("a")), Borrowed(rootOf("c"))))))

  pure val xSink: Set[GrantUri] = held(xStarted, "b", x).filter(grant => grant.resource.kind == "sink")
  pure val xComponent: Set[GrantUri] = held(xStarted, "b", x).filter(grant => grant.resource.kind == "component")

  /// x が、受け取った参照で c の component を起動し、sink を渡す。
  pure val yLaunched: World =
    xStarted.setBy("b", endpoint =>
      xComponent.fold(endpoint, (current, component) =>
        start(current, Set(x), component, xSink.map(grant => Borrowed(grant)))))

  pure val yActivation: int = xStarted.get("b").next
  pure val y: ActivationKey = { parent: "b", activation: yActivation }
  pure val yStarted: World = settle(yLaunched)

  // ---- 筋書き ----

  /// 起動。x は a の sink を、y はそこから派生した grant を持つ。どちらも失効していない。
  run startTest =
    assert(and {
      xSink.size() == 1,
      xComponent.size() == 1,
      xSink.forall(grant => isLiveFor(xStarted, grant, "b")),
      // derive の応答を待つ間、init は送られていない。
      not(yLaunched.get("c").hosted.has(y)),
      yLaunched.get("b").started.get(yActivation).sentRevision == -1,
      yStarted.get("c").hosted.has(y),
      held(yStarted, "c", y).size() == 1,
      held(yStarted, "c", y).forall(grant => isLiveFor(yStarted, grant, "c")),
      nothingPending(yStarted),
    })

  /// 差し替え。a が x から sink を外す。x は、先に y から外してから、反映を宣言する。
  run reviseTest = {
    pure val asked = settle(yStarted.setBy("a", endpoint => revise(endpoint, 1, Set(Borrowed(rootOf("c"))))))
    pure val passedDown = settle(asked.setBy("b", endpoint => revise(endpoint, yActivation, Set())))
    pure val yApplied = settle(passedDown.setBy("c", endpoint => commitRevision(endpoint, y)))
    pure val xApplied = settle(yApplied.setBy("b", endpoint => commitRevision(endpoint, x)))
    assert(and {
      // 反映を宣言するまで、x は sink を使ってよく、grant も生きている。
      xSink.subseteq(held(asked, "b", x)),
      xSink.forall(grant => isLiveFor(asked, grant, "b")),
      mayCommitRevision(asked.get("b"), x),
      // y が手放すと、y の grant は失効する。x の grant は、まだ生きている。
      held(yApplied, "c", y) == Set(),
      held(yStarted, "c", y).forall(grant => not(isLiveFor(yApplied, grant, "c"))),
      xSink.forall(grant => isLiveFor(yApplied, grant, "b")),
      // x が手放すと、x の grant も失効する。
      held(xApplied, "b", x) == xComponent,
      xSink.forall(grant => not(isLiveFor(xApplied, grant, "b"))),
      xApplied.get("a").started.get(1).acknowledgedRevision == 1,
      nothingPending(xApplied),
    })
  }

  /// 規則の違反。y がまだ sink を持っているのに、x が反映を宣言すると、x は panic を起こす。
  /// 失敗は a に伝わり、x と y は片付けられる。
  run prematureCommitTest = {
    pure val asked = settle(yStarted.setBy("a", endpoint => revise(endpoint, 1, Set(Borrowed(rootOf("c"))))))
    pure val violated = asked.setBy("b", endpoint => commitRevision(endpoint, x))
    pure val ended = settle(violated)
    assert(and {
      stillLent(asked.get("b"), x, closing(asked.get("b").hosted.get(x))),
      violated.get("b").hosted.get(x).status == Disposing,
      nothingRunning(ended),
      nothingLent(ended),
      nothingPending(ended),
    })
  }

  /// 停止。a が x を止めると、x は y を止め、y が終わってから x が終わる。渡した grant は、すべて失効する。
  run disposeTest = {
    pure val asked = yStarted.setBy("a", endpoint => dispose(endpoint, 1))
    pure val received = deliverAll(asked)
    pure val ended = settle(received)
    assert(and {
      received.get("b").hosted.get(x).status == Disposing,
      // 上の層が解放処理を終えるまで、x は sink を使ってよく、y も動いている。
      mayAct(received.get("b").hosted.get(x)),
      received.get("c").hosted.get(y).status == Working,
      nothingRunning(ended),
      nothingLent(ended),
      nothingPending(ended),
    })
  }

  /// 失敗。y が panic を起こすと、x に伝わる。x の上の層が何もしなくても、y は片付けられる。x は動き続ける。
  run panicTest = {
    pure val failed = settle(yStarted.setBy("c", endpoint => panic(endpoint, y)))
    assert(and {
      not(failed.get("c").hosted.has(y)),
      not(failed.get("b").started.has(yActivation)),
      failed.get("b").hosted.get(x).status == Working,
      held(yStarted, "c", y).forall(grant => not(isLiveFor(failed, grant, "c"))),
      xSink.forall(grant => isLiveFor(failed, grant, "b")),
      nothingPending(failed),
    })
  }

  /// 起動の取り消し。derive の応答を待つ間に停止を求めると、子には何も送らない。後から届いた grant は、すぐ失効させる。
  run cancelBeforeInitTest = {
    pure val cancelled = yLaunched.setBy("b", endpoint => dispose(endpoint, yActivation))
    pure val ended = settle(cancelled)
    assert(and {
      not(cancelled.get("b").started.has(yActivation)),
      not(ended.get("c").hosted.has(y)),
      // a は derive に応えて grant を作ったが、b がすぐに失効させた。
      ended.get("a").issuer.grants.keys().filter(id => ended.get("a").issuer.grants.get(id).holder == "c").size() == 1,
      ended.get("a").issuer.grants.keys().forall(id =>
        ended.get("a").issuer.grants.get(id).holder != "c" or not(isLive(ended.get("a").issuer, id))),
      nothingPending(ended),
    })
  }

  /// 強制終了。a が x を強制終了すると、x に渡した grant はすぐ失効し、y の grant も一緒に失効する。
  /// x は、次に a へ報告したときに 1201 を受け取り、自分で終わる。
  run terminateTest = {
    pure val terminated = settle(yStarted.setBy("a", endpoint => terminate(endpoint, 1)))
    pure val reported = settle(terminated.setBy("b", endpoint => panic(endpoint, x)))
    assert(and {
      xSink.forall(grant => not(isLiveFor(terminated, grant, "b"))),
      held(yStarted, "c", y).forall(grant => not(isLiveFor(terminated, grant, "c"))),
      // 強制終了しただけでは、x と y は動いたまま残る（孤児）。
      terminated.get("b").hosted.has(x),
      terminated.get("c").hosted.has(y),
      nothingRunning(reported),
      nothingPending(reported),
    })
  }
}
