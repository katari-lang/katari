// -*- mode: Bluespec; -*-
/// Component 層の筋書き。網が素直に届ける（落とさず、重複させず、入れ替えない）ときの、代表的な流れを確かめる。
/// 仕様を読むときの例でもある。乱れた網での検査は protocolModel にある。
///
/// 登場するのは、運用者 a と、エンドポイント b・c である。a が b の component を起動し（instance x）、
/// x が c の component を起動する（instance y）。a は自分の sink を x に渡し、x はそれを y に渡す。
module scenarios {
  import lifetime.* from "./lifetime"
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"
  import component.* from "./component"

  type World = Did -> Endpoint

  pure val DIDS = Set("a", "b", "c")

  pure def sinkOf(did: Did): Resource = { issuer: did, kind: "sink", resourceId: "events" }
  pure def componentOf(did: Did): Resource = { issuer: did, kind: "component", resourceId: "main" }
  pure def rootOf(did: Did): GrantUri = grantUri(componentOf(did), did, 1)

  pure val initial: World = DIDS.mapBy(did => {
    self: did,
    issuer: issue(emptyIssuer(did), componentOf(did), "a").issuer,
    rootGrants: if (did == "a") DIDS.map(each => rootOf(each)) else Set(),
    hosted: Map(), closedInstances: Set(), lastEnd: None, lastRejection: None,
    started: Map(),
    outbox: Map(),
    next: 1,
  })

  // ---- 素直な網と、協力的な上の層 ----

  /// 一つのリクエストを届け、その応答を送信者に返す。
  pure def exchange(world: World, sender: Did, id: int): World = {
    pure val entry = world.get(sender).outbox.get(id)
    pure val handled = handle(world.get(entry.receiver), sender, entry.message, true)
    pure val delivered = world.set(entry.receiver, handled.endpoint)
    delivered.setBy(sender, current => receiveAnswer(current, id, handled.answer))
  }

  /// 応答を待っているリクエストを、すべて一度ずつ届ける。
  pure def deliverAll(world: World): World =
    DIDS.fold(world, (outer, did) =>
      world.get(did).outbox.keys().fold(outer, (inner, id) =>
        if (inner.get(did).outbox.get(id).delivery == Pending) exchange(inner, did, id) else inner))

  /// 停止を求められた instance の上の層が、解放処理をすぐに終える。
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
    DIDS.forall(did => world.get(did).outbox.keys().forall(id => not(outstanding(world.get(did).outbox.get(id).delivery))))

  pure def nothingRunning(world: World): bool =
    DIDS.forall(did => world.get(did).hosted.keys() == Set() and world.get(did).started.keys() == Set())

  /// root grant のほかに、失効していない grant が残っていない。
  pure def nothingLent(world: World): bool =
    DIDS.forall(did => world.get(did).issuer.grants.keys().forall(id => id == rootOf(did).key or not(isLive(world.get(did).issuer, id))))

  pure def isLiveFor(world: World, grant: GrantUri, holder: Did): bool =
    check(world.get(grant.resource.issuer).issuer, grant, holder) == Passed(grant.resource)

  pure def held(world: World, did: Did, key: InstanceKey): Set[GrantUri] =
    usable(world.get(did).hosted.get(key))

  // ---- 筋書きの部品 ----

  pure val x: InstanceKey = { parent: "a", instanceId: 1 }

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

  pure val yInstanceId: int = xStarted.get("b").next
  pure val y: InstanceKey = { parent: "b", instanceId: yInstanceId }
  pure val yStarted: World = settle(yLaunched)

  // ---- 筋書き ----

  /// b は a に登録を依頼する前に URI を決める。c は a が登録して初めてその権利を使える。
  run registrationBeforeUseTest = {
    pure val prepared = yLaunched.get("b").started.get(yInstanceId).arguments
    pure val expected = prepared.map(argument => argument.grant)
    assert(and {
      expected.size() == 1,
      prepared.forall(argument => not(argument.registered)),
      expected.forall(uri =>
        uri.resource == sinkOf("a") and uri.key.grantor == "b" and
        check(yLaunched.get("a").issuer, uri, "c") == Denied(UNKNOWN_GRANT)),
      held(yStarted, "c", y) == expected,
      expected.forall(uri => isLiveFor(yStarted, uri, "c")),
    })
  }

  /// 同じ時計で二度起動しても、前回の時刻を下位部分に持ち越さない。
  run consecutiveStartsTest = {
    pure val parent = collect(initial.get("a"), 60000)
    pure val first = start(parent, Set(), rootOf("b"), Set())
    pure val second = start(first, Set(), rootOf("b"), Set())
    pure val finalWorld = settle(initial.set("a", second).set("b", collect(initial.get("b"), 60000)))
    assert(and {
      second.started.keys().size() == 2,
      second.started.keys().forall(id => timestamp(id) == 60000),
      finalWorld.get("b").hosted.keys().size() == 2,
      nothingPending(finalWorld),
    })
  }

  /// 起動。x は a の sink を、y はそこから派生した grant を持つ。どちらも失効していない。
  run startTest =
    assert(and {
      xSink.size() == 1,
      xComponent.size() == 1,
      xSink.forall(grant => isLiveFor(xStarted, grant, "b")),
      // derive の応答を待つ間、init は送られていない。
      not(yLaunched.get("c").hosted.has(y)),
      yLaunched.get("b").started.get(yInstanceId).sentRevision == -1,
      yStarted.get("c").hosted.has(y),
      held(yStarted, "c", y).size() == 1,
      held(yStarted, "c", y).forall(grant => isLiveFor(yStarted, grant, "c")),
      nothingPending(yStarted),
    })

  /// 差し替え。a が x から sink を外す。x は、先に y から外してから、反映を宣言する。
  run reviseTest = {
    pure val asked = settle(yStarted.setBy("a", endpoint => revise(endpoint, 1, Set(Borrowed(rootOf("c"))))))
    pure val passedDown = settle(asked.setBy("b", endpoint => revise(endpoint, yInstanceId, Set())))
    pure val yApplied = settle(passedDown.setBy("c", endpoint => commitRevision(endpoint, y, endpoint.hosted.get(y).latestRevision)))
    pure val xApplied = settle(yApplied.setBy("b", endpoint => commitRevision(endpoint, x, endpoint.hosted.get(x).latestRevision)))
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

  /// 同じ y に同じ sink を渡し続ける間は貸し出しを継続し、閉じてから渡し直すと新しい引数になる。
  run lendAgainTest = {
    pure val sources = xSink.map(grant => Borrowed(grant))
    pure def applyArguments(world: World, wanted: Set[Source]): World = {
      pure val sent = settle(world.setBy("b", endpoint => revise(endpoint, yInstanceId, wanted)))
      settle(sent.setBy("c", endpoint => commitRevision(endpoint, y, endpoint.hosted.get(y).latestRevision)))
    }
    pure def grantIds(world: World): Set[int] =
      world.get("b").started.get(yInstanceId).arguments.map(argument => argument.grant.key.grantId)
    pure val kept = applyArguments(yStarted, sources)
    pure val removed = applyArguments(kept, Set())
    pure val restored = applyArguments(removed, sources)
    pure val original = held(yStarted, "c", y)
    pure val current = held(restored, "c", y)
    assert(and {
      grantIds(yStarted).size() == 1,
      grantIds(kept) == grantIds(yStarted),
      held(kept, "c", y) == original,
      grantIds(removed) == Set(),
      held(removed, "c", y) == Set(),
      grantIds(restored).size() == 1,
      grantIds(restored) != grantIds(yStarted),
      current.size() == 1,
      original.forall(grant => not(isLiveFor(restored, grant, "c"))),
      current.forall(grant => grant.resource == sinkOf("a") and isLiveFor(restored, grant, "c")),
      restored.get("b").started.get(yInstanceId).acknowledgedRevision == 3,
      nothingPending(restored),
    })
  }

  /// 規則の違反。y がまだ sink を持っているのに、x が反映を宣言すると、x は panic を起こす。
  /// 失敗は a に伝わり、x と y は片付けられる。
  run prematureCommitTest = {
    pure val asked = settle(yStarted.setBy("a", endpoint => revise(endpoint, 1, Set(Borrowed(rootOf("c"))))))
    pure val violated = asked.setBy("b", endpoint => commitRevision(endpoint, x, endpoint.hosted.get(x).latestRevision))
    pure val ended = settle(violated)
    assert(and {
      stillLent(asked.get("b"), x, closing(asked.get("b").hosted.get(x))),
      violated.get("b").hosted.get(x).status == Disposing,
      nothingRunning(ended),
      nothingLent(ended),
      nothingPending(ended),
    })
  }

  /// 引数から外す sink を使った転送の終了まで、revised を報告しない。
  run reviseDuringUploadTest = {
    pure val endpoint = xStarted.get("b")
    pure val id = endpoint.next
    pure val uploading = xSink.fold(endpoint, (current, sink) => prepareEmit(current, x, sink))
    pure val asked = settle(xStarted.set("b", uploading).setBy("a", parent => revise(parent, 1, Set(Borrowed(rootOf("c"))))))
    pure val waiting = asked.get("b")
    pure val sent = finishPreparation(waiting, id, false)
    assert(and {
      not(mayCommitRevision(waiting, x)),
      not(mayCommitRevision(sent, x)),
      mayCommitRevision(finishPreparation(waiting, id, true), x),
      mayCommitRevision(receiveAnswer(sent, id, Done), x),
    })
  }

  /// Blob の転送中に dispose が届く。確定用の POST に進んだ後は、もう中断だけでは終われない。
  run disposeDuringUploadTest = {
    pure val endpoint = xStarted.get("b")
    pure val id = endpoint.next
    pure val uploading = xSink.fold(endpoint, (current, sink) => prepareEmit(current, x, sink))
    pure val asked = deliverAll(xStarted.set("b", uploading).setBy("a", parent => dispose(parent, 1)))
    pure val stopping = commitDispose(asked.get("b"), x)
    pure val cancelled = finishPreparation(stopping, id, true)
    pure val sent = finishPreparation(stopping, id, false)
    assert(and {
      not(mayFinishDispose(stopping, x)),
      mayFinishDispose(cancelled, x),
      finishPreparation(cancelled, id, false) == cancelled,
      finishPreparation(sent, id, true) == sent,
      not(mayFinishDispose(sent, x)),
      mayFinishDispose(receiveAnswer(sent, id, Done), x),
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
      not(failed.get("b").started.has(yInstanceId)),
      failed.get("b").hosted.get(x).status == Working,
      held(yStarted, "c", y).forall(grant => not(isLiveFor(failed, grant, "c"))),
      xSink.forall(grant => isLiveFor(failed, grant, "b")),
      nothingPending(failed),
    })
  }

  /// 起動の取り消し。derive の応答を待つ間に停止を求めると、子には何も送らない。登録前に閉じる。
  run cancelBeforeInitTest = {
    pure val cancelled = yLaunched.setBy("b", endpoint => dispose(endpoint, yInstanceId))
    pure val ended = settle(cancelled)
    assert(and {
      not(cancelled.get("b").started.has(yInstanceId)),
      not(ended.get("c").hosted.has(y)),
      yLaunched.get("b").started.get(yInstanceId).arguments.forall(argument =>
        ended.get("a").issuer.closedGrants.contains(argument.grant.key)),
      nothingPending(ended),
    })
  }

  /// すでに子が使っている引数は残し、次の版のための未送信分だけを閉じる。
  run stopDuringRevisionPreparationTest = {
    pure val parent = yStarted.get("b")
    pure val pending = revise(parent, yInstanceId, xSink.union(xComponent).map(uri => Borrowed(uri)))
    pure val stopping = dispose(pending, yInstanceId)
    pure val old = held(yStarted, "c", y)
    pure val added = pending.started.get(yInstanceId).arguments.filter(argument => not(argument.registered))
    pure val late = receiveAnswer(stopping, parent.next, Declined(CREATION_EXPIRED))
    pure val ended = settle(yStarted.set("b", late))
    assert(and {
      added.size() == 1, stopping.outbox.get(parent.next).delivery == Abandoned,
      added.forall(argument => stopping.outbox.keys().exists(id =>
        stopping.outbox.get(id).message == Revoke(argument.grant))),
      grantsOf(stopping.started.get(yInstanceId).arguments) == old,
      late == stopping, ended.get("b").hosted.get(x).status == Working,
      old.forall(uri => not(isLiveFor(ended, uri, "c"))), nothingPending(ended),
    })
  }

  /// portal が両枝から受け取った参照を一つの継続に貸す。どちらの終了でも継続を止める。
  run sharedContinuationTest = {
    pure val second = { parent: "a", instanceId: xStarted.get("a").next }
    pure val branches = Set(x, second)
    pure val otherSink = { ...sinkOf("a"), resourceId: "other" }
    pure val together = settle(xStarted.setBy("a", actor =>
      start(actor, Set(), rootOf("b"), Set(Own(otherSink)))))
    pure val inputs = xSink.union(held(together, "b", second))
    pure val joined = settle(together.setBy("b", actor =>
      xComponent.fold(actor, (current, component) =>
        start(current, branches, component, inputs.map(uri => Borrowed(uri))))))
    pure val loans = held(joined, "c", y)
    assert(and {
      loans.size() == 2, loans.map(uri => uri.resource) == Set(sinkOf("a"), otherSink),
      branches.forall(key => {
        pure val ended = settle(joined.setBy("a", actor => dispose(actor, key.instanceId)))
        and {
          spawnedFrom(joined.get("b"), key) == Set(yInstanceId),
          ended.get("b").hosted.keys() == branches.exclude(Set(key)),
          not(ended.get("c").hosted.has(y)), not(ended.get("b").started.has(yInstanceId)),
          loans.forall(uri => not(isLiveFor(ended, uri, "c"))), nothingPending(ended),
        }
      }),
    })
  }

  /// 強制終了。a が x を強制終了すると、x に渡した grant はすぐ失効し、y の grant も一緒に失効する。
  /// 親が待つのをやめても dispose は届く。
  run terminateTest = {
    pure val terminated = yStarted.setBy("a", endpoint => terminate(endpoint, 1))
    pure val reported = settle(terminated)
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

  /// init の応答も初回配送も待たずに閉じる。閉じた後に届いた写しでは起動できない。
  run cancelUnconfirmedInitTest = {
    pure val parent = start(initial.get("a"), Set(), rootOf("b"), Set())
    pure val entry = parent.outbox.get(2)
    pure val requested = dispose(parent, 1)
    pure val closed = settle(initial.set("a", requested))
    pure val after = collect(closed.get("b"), WINDOW_MILLIS + 1)
    pure val accepted = handle(initial.get("b"), "a", entry.message, true).endpoint
    pure val finished = settle(initial.set("a", requested).set("b", accepted))
    assert(and {
      requested.outbox.get(2).delivery == Abandoned,
      closed.get("a").lastEnd == Some({ instanceId: 1, outcome: NeverStarted }),
      handle(closed.get("b"), "a", entry.message, true).answer == Declined(ALREADY_CLOSED),
      after.closedInstances == Set(),
      handle(after, "a", entry.message, true).answer == Declined(CREATION_EXPIRED),
      finished.get("a").lastEnd == Some({ instanceId: 1, outcome: Completed }),
      nothingRunning(finished), nothingPending(finished),
    })
  }

  run oldAndIndependentKeysTest = {
    pure val provider = initial.get("b")
    pure val second = issue(provider.issuer, componentOf("b"), "c")
    pure val opened = handleInit({ ...provider, issuer: second.issuer }, "a", rootOf("b"), 1, Set(), true).endpoint
    pure val other = handleInit(opened, "c", second.uri, 1, Set(), true).endpoint
    pure val closed = handleDispose(other, "a", 1).endpoint
    pure val later = collect(finishDispose(commitDispose(closed, x), x), WINDOW_MILLIS + 1)
    pure val retry = handleInit(later, "c", second.uri, 1, Set(), true)
    assert(and {
      other.hosted.keys().size() == 2,
      retry.answer == Done, retry.endpoint == later, later.hosted.keys().size() == 1,
      handleInit(later, "c", rootOf("b"), 1, Set(), true).answer == Declined(INSTANCE_ID_REUSED),
      handleDispose(later, "a", 1).endpoint == later,
    })
  }

  run cancelAfterRegistrationTest = {
    pure val parent = yLaunched.get("b")
    pure val sent = parent.outbox.keys().filter(id => parent.outbox.get(id).delivery == Pending)
    pure val provider = sent.fold(yLaunched.get("a"), (current, id) =>
      handle(current, "b", parent.outbox.get(id).message, true).endpoint)
    pure val settledWorld = settle(yLaunched.set("a", provider).set("b", dispose(parent, yInstanceId)))
    assert(and {
      sent.size() == 1, nothingPending(settledWorld),
      parent.started.get(yInstanceId).arguments.forall(argument =>
        isLive(provider.issuer, argument.grant.key) and not(isLiveFor(settledWorld, argument.grant, "c"))),
    })
  }

  /// A → B → A。値が同じでも、最初の報告で B を閉じてはいけない。
  run repeatedSnapshotTest = {
    pure val other = { ...sinkOf("a"), resourceId: "second" }
    pure val first = revise(xStarted.get("a"), 1, Set(Own(sinkOf("a"))))
    pure val second = revise(first, 1, Set(Own(other)))
    pure val third = revise(second, 1, Set(Own(sinkOf("a"))))
    pure val previous = handleReport(third, "b", 1, Revised(1)).endpoint
    pure val latest = handleReport(previous, "b", 1, Revised(3)).endpoint
    pure val grants = second.started.get(1).arguments.filter(argument => argument.source == Own(other))
    assert(and {
      grants.size() == 1,
      grants.forall(argument => isLive(previous.issuer, argument.grant.key) and
        not(isLive(latest.issuer, argument.grant.key))),
      grantsOf(latest.started.get(1).arguments) == xSink,
      handleReport(latest, "b", 1, Revised(1)).endpoint == latest,
      handleReport(latest, "b", 1, Revised(4)).answer == Declined(INVALID_PARAMS),
    })
  }

  /// 回収後の終了要求は、過去に実行したかどうかを断定しない。
  run unknownAfterCollectionTest = {
    pure val started = handleInit(initial.get("b"), "a", rootOf("b"), 1, Set(), true).endpoint
    pure val later = collect(started, WINDOW_MILLIS + 1)
    pure val stopping = handleDispose(later, "a", 1).endpoint
    pure val ended = finishDispose(commitDispose(stopping, x), x)
    pure val delivered = receiveAnswer(ended, stopping.next, Done)
    pure val replay = handleDispose(delivered, "a", 1)
    assert(and {
      ended.closedInstances == Set(),
      ended.outbox.get(stopping.next).message == Report({ instanceId: 1, event: Disposed(Completed) }),
      handleDispose(ended, "a", 1).endpoint == ended,
      replay.endpoint.outbox.get(delivered.next).message == Report({ instanceId: 1, event: Disposed(Indeterminate) }),
      handleInit(replay.endpoint, "a", rootOf("b"), 1, Set(), true).answer == Declined(CREATION_EXPIRED),
    })
  }

  run startupRejectedTest = {
    pure val launched = start(initial.get("a"), Set(), rootOf("b"), Set())
    pure val rejected = receiveAnswer(launched, 2, Declined(REVOKED))
    pure val unknown = receiveAnswer(launched, 2, Declined(CREATION_EXPIRED))
    assert(and {
      rejected.lastRejection == Some({ instanceId: 1, operation: Startup, code: REVOKED }),
      rejected.lastEnd == None, not(rejected.started.has(1)),
      unknown.lastRejection == None,
      unknown.lastEnd == Some({ instanceId: 1, outcome: Indeterminate }),
      receiveAnswer(rejected, 2, Done) == rejected,
    })
  }

  run updateRejectedTest = {
    pure val sent = revise(xStarted.get("a"), 1, Set())
    pure val rejected = reviseAnswered(sent, 1, 1, Declined(INVALID_PARAMS))
    pure val ended = handleReport(rejected, "b", 1, Disposed(Completed)).endpoint
    pure val failedEnd = handleReport(rejected, "b", 1, Disposed(Crashed(problem("tag:example.org,2026:cleanup")))).endpoint
    pure val newer = revise(sent, 1, Set(Borrowed(rootOf("b"))))
    pure val failed = receiveAnswer(newer, sent.next, Declined(REVOKED))
    assert(and {
      rejected.started.get(1).disposeSent,
      ended.lastRejection == Some({ instanceId: 1, operation: Update(1), code: INVALID_PARAMS }),
      ended.lastEnd == Some({ instanceId: 1, outcome: Completed }),
      failedEnd.lastRejection == ended.lastRejection,
      failedEnd.lastEnd == Some({ instanceId: 1, outcome: Crashed(problem("tag:example.org,2026:cleanup")) }),
      newer.started.get(1).unsent,
      reviseAnswered(newer, 1, 1, Declined(INVALID_PARAMS)) == newer,
      failed.lastRejection == Some({ instanceId: 1, operation: PreparingUpdate, code: REVOKED }),
      failed.started.get(1).disposeSent,
    })
  }

  /// 早期通知は init の応答を追い越せる。元の理由を親が再送出する例。
  run propagateProblemTest = {
    pure val error = { reason: "tag:example.org,2026:error:custom", diagnostics: "opaque detail" }
    pure val launched = start(initial.get("a"), Set(), rootOf("b"), Set())
    pure val sent = Panicked(error)
    pure val reported = handleReport(launched, "b", 1, sent).endpoint
    pure val ended = handleReport(reported, "b", 1, Disposed(Crashed(error))).endpoint
    // c から受け取った未知の理由を b がそのまま a に渡す。後から起きた別の失敗で上書きしない。
    pure val failed = yStarted.setBy("c", actor => panicWith(actor, y, error))
    pure val parent = failed.get("b")
    pure val nextWorld = exchange(failed, "c", yStarted.get("c").next)
    pure val propagated = match childFailure(parent, "c", yInstanceId, sent) {
      | Some(original) => settle(nextWorld.setBy("b", actor => panic(panicWith(actor, x, original), x)))
      | None => nextWorld
    }
    assert(and {
      childFailure(launched, "c", 1, sent) == None,
      childFailure(launched, "b", 1, sent) == Some(error),
      reported.started.get(1).disposeSent,
      receiveAnswer(reported, 2, Done) == reported,
      childFailure(reported, "b", 1, sent) == None,
      childFailure(reported, "b", 1, Disposed(Crashed(error))) == None,
      childFailure(ended, "b", 1, sent) == None,
      ended.lastEnd == Some({ instanceId: 1, outcome: Crashed(error) }),
      propagated.get("a").lastEnd == ended.lastEnd,
      nothingRunning(propagated), nothingLent(propagated),
    })
  }

  run waitingRevisionTest = {
    pure val actor = xStarted.get("b")
    pure val sending = xSink.fold(actor, (current, sink) => prepareEmit(current, x, sink))
    pure val changed = handleRevise(sending, "a", 1, 1, Set(), true).endpoint
    pure val waiting = commitRevision(changed, x, 1)
    pure val newer = handleRevise(waiting, "a", 1, 2, xSink, true).endpoint
    pure val cancelled = finishPreparation(waiting, actor.next, true)
    assert(and {
      waiting.hosted.get(x).waitingForUses,
      cancelled.hosted.get(x).appliedRevision == 1,
      not(cancelled.hosted.get(x).waitingForUses),
      finishPreparation(newer, actor.next, true).hosted.get(x).appliedRevision == 0,
      not(newer.hosted.get(x).waitingForUses),
    })
  }

  run cleanupRefusalTest = {
    pure val started = xStarted.get("a")
    pure val stopped = dispose(started, 1)
    pure val refused = receiveAnswer(stopped, started.next, Declined(UNAUTHORIZED))
    pure val revoking = initial.get("a").enqueue("b", Revoke(rootOf("b")), None)
    pure val failed = receiveAnswer(revoking, 1, Declined(UNAUTHORIZED))
    assert(and {
      refused.started.has(1), refused.lastEnd == None,
      cleanupRejection(refused.outbox.get(started.next)) == Some(UNAUTHORIZED),
      cleanupRejection(failed.outbox.get(1)) == Some(UNAUTHORIZED),
    })
  }
}
