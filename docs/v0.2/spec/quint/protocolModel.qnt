// -*- mode: Bluespec; -*-
/// リソース層と Component 層の検査用のモデル。
///
/// エンドポイント a・b・c が、それぞれ component を一つと sink を一つ持つ。a は運用者として
/// 三つの component への root grant を持ち、activation の木の根を起動する。activation は
/// 受け取った grant を使い、子を起動し、引数を差し替え、止める。
///
/// RPC 層は、rpcModel で確かめた性質に置き換えてある。
///   - リクエストは落ちず、重複し、順序が入れ替わる。
///   - 受信者は同じ (Sender, id) を一度だけ処理し、再送には記録した応答を返す。
///   - 送り続けるリクエストは保持期間を過ぎても届くので、受信者は記録を忘れて処理し直しうる。
///     ただし、送信者が応答を受け取った後は処理し直さない（rpcModel の notProcessedAfterDelivery）。
///   - 送り続けないリクエストは、応答を待たずに諦めうる。諦めた後に届くこともある。
///
///   quint run protocolModel.qnt --main protocolSound --max-steps 100 --invariant safety
///   quint run protocolModel.qnt --main protocolSound --max-steps 100 --invariant safety --step reviseOnlyStep
///   quint run protocolModel.qnt --main protocolWithoutWaiting --max-steps 100 --invariant safety --step reviseOnlyStep
module protocolModel {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"
  import component.* from "./component"

  /// 手放す grant を使う送信に応答が返るまで、revised・disposed の報告を待つ。
  const WAITS_FOR_USES: bool
  /// 運用者が強制終了を使う。
  const FORCES: bool

  pure val DIDS = Set("a", "b", "c")
  pure val OPERATOR = "a"

  pure def sinkOf(did: Did): Resource = { issuer: did, kind: "sink", name: "events" }
  pure def componentOf(did: Did): Resource = { issuer: did, kind: "component", name: "main" }

  var endpoints: Did -> Endpoint
  /// RPC 層の記録：受信者ごとの、処理済みの (Sender, id) と応答。
  var answered: Did -> ((Did, int) -> Answer)
  var responses: Set[{ receiver: Did, id: int, answer: Answer }]
  /// 検査用：強制終了を使った。寿命の安全性は、使わない限りで成り立つ。
  var forced: bool

  pure val initialEndpoints: Did -> Endpoint = DIDS.mapBy(did => {
    self: did,
    issuer: {
      self: did,
      grants: Map(1 -> { holder: OPERATOR, target: componentOf(did), derivedFrom: None, ancestors: Set(), revoked: false }),
      next: 2,
    },
    rootGrants: if (did == OPERATOR) DIDS.map(each => { resource: componentOf(each), grant: 1 }) else Set(),
    hosted: Map(),
    started: Map(),
    outbox: Map(),
    next: 1,
  })

  action init = all {
    endpoints' = initialEndpoints,
    answered' = DIDS.mapBy(_ => Map()),
    responses' = Set(),
    forced' = false,
  }

  // ---- 引数の用意 ----

  /// 起動する側が渡してよい grant。木の根では root grant、そうでなければ起動する側の activation が使える grant。
  pure def offered(endpoint: Endpoint, spawnedBy: Set[ActivationKey]): Set[GrantUri] =
    if (spawnedBy == Set()) endpoint.rootGrants
    else spawnedBy.map(key => usable(endpoint.hosted.get(key))).flatten()

  pure def sourcesFor(endpoint: Endpoint, spawnedBy: Set[ActivationKey]): Set[Source] =
    offered(endpoint, spawnedBy).map(grant => Borrowed(grant)).union(Set(Own(sinkOf(endpoint.self))))

  type Preparation = { world: Did -> Endpoint, arguments: Set[Argument], failed: bool }

  /// 引数ごとに、子を holder とする grant を用意する。同じ activation にすでに渡してあるものは、そのまま使う。
  /// grant/derive の往復は一歩にまとめてある。
  pure def prepare(world: Did -> Endpoint, self: Did, holder: Did, existing: Set[Argument], sources: Set[Source], revision: int): Preparation =
    sources.fold({ world: world, arguments: Set(), failed: false }, (state, source) => {
      pure val reused = existing.filter(argument => argument.source == source)
      if (reused != Set())
        { ...state, arguments: state.arguments.union(reused.map(argument => { ...argument, lastRevision: revision })) }
      else match source {
        | Own(target) => {
            pure val issued = issue(state.world.get(self).issuer, target, holder)
            {
              world: state.world.setBy(self, current => { ...current, issuer: issued.issuer }),
              arguments: state.arguments.union(Set({ source: source, grant: issued.uri, lastRevision: revision })),
              failed: state.failed,
            }
          }
        | Borrowed(grant) => {
            pure val owner = grant.resource.issuer
            pure val derived = derive(state.world.get(owner).issuer, self, [{ grant: grant, holder: holder }])
            match derived.derivation {
              | DeriveDenied(_) => { ...state, failed: true }
              | Derived(uris) => {
                  world: state.world.setBy(owner, current => { ...current, issuer: derived.issuer }),
                  arguments: state.arguments.union(Set({ source: source, grant: uris[0], lastRevision: revision })),
                  failed: state.failed,
                }
            }
          }
      }
    })

  // ---- 上の層の操作 ----

  pure def actors(endpoint: Endpoint): Set[ActivationKey] =
    endpoint.hosted.keys().filter(key => mayAct(endpoint.hosted.get(key)))

  action launch(did: Did, spawnedBy: Set[ActivationKey], component: GrantUri, sources: Set[Source]): bool = {
    val prepared = prepare(endpoints, did, component.resource.issuer, Set(), sources, 0)
    all {
      endpoints.get(did).started.keys().size() < 2,
      spawnedBy != Set() or did == OPERATOR,
      not(prepared.failed),
      endpoints' = prepared.world.setBy(did, current => start(current, spawnedBy, component, prepared.arguments)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action launchStep = {
    nondet did = oneOf(DIDS)
    nondet spawnedBy = oneOf(actors(endpoints.get(did)).powerset().filter(chosen => chosen.size() <= 2))
    nondet component = oneOf(offered(endpoints.get(did), spawnedBy).filter(grant => grant.resource.kind == "component"))
    nondet sources = oneOf(sourcesFor(endpoints.get(did), spawnedBy).powerset())
    launch(did, spawnedBy, component, sources)
  }

  /// 上の層が子を操作できる。木の根は運用者が、それ以外は起動した activation が操作する。
  pure def mayDirect(endpoint: Endpoint, activation: int): bool =
    endpoint.started.get(activation).spawnedBy.forall(key =>
      if (endpoint.hosted.has(key)) mayAct(endpoint.hosted.get(key)) else false)

  action reviseStep = {
    nondet did = oneOf(DIDS)
    nondet activation = oneOf(endpoints.get(did).started.keys().filter(each =>
      mayDirect(endpoints.get(did), each)
        and not(endpoints.get(did).started.get(each).disposeRequested)
        and endpoints.get(did).started.get(each).preparedRevision < 2))
    val row = endpoints.get(did).started.get(activation)
    nondet sources = oneOf(sourcesFor(endpoints.get(did), row.spawnedBy).powerset())
    val prepared = prepare(endpoints, did, row.child, row.arguments, sources, row.preparedRevision + 1)
    all {
      not(prepared.failed),
      endpoints' = prepared.world.setBy(did, current => revise(current, activation, prepared.arguments)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action disposeStep = {
    nondet did = oneOf(DIDS)
    nondet activation = oneOf(endpoints.get(did).started.keys().filter(each =>
      mayDirect(endpoints.get(did), each) and not(endpoints.get(did).started.get(each).disposeRequested)))
    all {
      endpoints' = endpoints.setBy(did, current => dispose(current, activation)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action terminateStep = {
    nondet did = oneOf(DIDS)
    nondet activation = oneOf(endpoints.get(did).started.keys())
    all {
      FORCES,
      endpoints' = endpoints.setBy(did, current => terminate(current, activation)),
      forced' = true,
      answered' = answered, responses' = responses,
    }
  }

  action useStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(actors(endpoints.get(did)))
    nondet grant = oneOf(usable(endpoints.get(did).hosted.get(key)).filter(each => each.resource.kind != "component"))
    all {
      pendingUses(endpoints.get(did), key).size() < 2,
      endpoints' = endpoints.setBy(did, current => current.enqueue(grant.resource.issuer, Use(grant), Some(key), false)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action commitRevisionStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(endpoints.get(did).hosted.keys().filter(each => {
      val hosted = endpoints.get(did).hosted.get(each)
      hosted.status == Working
        and hosted.latestRevision > hosted.appliedRevision
        and (not(WAITS_FOR_USES) or pendingUses(endpoints.get(did), each).intersect(closing(hosted)) == Set())
    }))
    all {
      endpoints' = endpoints.setBy(did, current => commitRevision(current, key)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action commitDisposeStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(endpoints.get(did).hosted.keys().filter(each =>
      endpoints.get(did).hosted.get(each).status == Disposing and not(endpoints.get(did).hosted.get(each).disposeCommitted)))
    all {
      endpoints' = endpoints.setBy(did, current => commitDispose(current, key)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  pure def mayFinishDispose(endpoint: Endpoint, key: ActivationKey, waits: bool): bool = and {
    endpoint.hosted.get(key).status == Disposing,
    endpoint.hosted.get(key).disposeCommitted,
    spawnedFrom(endpoint, key) == Set(),
    not(waits) or pendingUses(endpoint, key) == Set(),
  }

  action finishDisposeStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(endpoints.get(did).hosted.keys().filter(each => mayFinishDispose(endpoints.get(did), each, WAITS_FOR_USES)))
    all {
      endpoints' = endpoints.setBy(did, current => finishDispose(current, key)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action panicStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(endpoints.get(did).hosted.keys().filter(each => endpoints.get(did).hosted.get(each).status == Working))
    all {
      endpoints' = endpoints.setBy(did, current => panic(current, key)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  // ---- 網と RPC 層 ----

  /// component が init を受け付けるか。同じリクエストには同じ答えを返す。
  pure def accepts(message: Message): bool =
    match message {
      | Init(request) => request.arguments.size() <= 2
      | _ => true
    }

  /// リクエストが届く。一度送ったリクエストの写しは網に残り続けるので、いつでも、何度でも届く。
  action deliver(sender: Did, id: int): bool = {
    val entry = endpoints.get(sender).outbox.get(id)
    val receiver = entry.receiver
    if (answered.get(receiver).has((sender, id))) all {
      responses' = responses.union(Set({ receiver: sender, id: id, answer: answered.get(receiver).get((sender, id)) })),
      endpoints' = endpoints, answered' = answered, forced' = forced,
    } else {
      val handled = handle(endpoints.get(receiver), sender, entry.message, accepts(entry.message))
      all {
        endpoints' = endpoints.set(receiver, handled.endpoint),
        answered' = answered.setBy(receiver, records => records.put((sender, id), handled.answer)),
        responses' = responses.union(Set({ receiver: sender, id: id, answer: handled.answer })),
        forced' = forced,
      }
    }
  }

  /// 応答を待っているリクエストが届く。
  action deliverStep = {
    nondet sender = oneOf(DIDS)
    nondet id = oneOf(endpoints.get(sender).outbox.keys().filter(each => endpoints.get(sender).outbox.get(each).delivery == Pending))
    deliver(sender, id)
  }

  /// 送信者が待つのをやめたリクエストの写しが、遅れて届く。
  action redeliverStep = {
    nondet sender = oneOf(DIDS)
    nondet id = oneOf(endpoints.get(sender).outbox.keys().filter(each => endpoints.get(sender).outbox.get(each).delivery != Pending))
    deliver(sender, id)
  }

  /// 応答が届く。待つのをやめた送信者は応答を捨てるので、待っているものだけを扱う。
  action answerStep = {
    nondet response = oneOf(responses.filter(each => endpoints.get(each.receiver).outbox.get(each.id).delivery == Pending))
    all {
      endpoints' = endpoints.setBy(response.receiver, current => receiveAnswer(current, response.id, response.answer)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action giveUpStep = {
    nondet did = oneOf(DIDS)
    nondet id = oneOf(endpoints.get(did).outbox.keys().filter(each =>
      endpoints.get(did).outbox.get(each).delivery == Pending and not(endpoints.get(did).outbox.get(each).persistent)))
    all {
      endpoints' = endpoints.setBy(did, current => {
        ...current,
        outbox: current.outbox.setBy(id, entry => { ...entry, delivery: Abandoned }),
      }),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  /// 受信者が記録を忘れる。送信者がまだ応答を待っている、送り続けるリクエストに限る。
  /// 忘れるのは最後に受け取ってから保持期間の後なので、それまでに返した応答は、送信者がもう待っていない。
  action forgetStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(answered.get(did).keys().filter(each => {
      val entry = endpoints.get(each._1).outbox.get(each._2)
      entry.persistent and entry.delivery == Pending
    }))
    all {
      answered' = answered.setBy(did, records => records.without(key)),
      responses' = responses.filter(response => not(response.receiver == key._1 and response.id == key._2)),
      endpoints' = endpoints, forced' = forced,
    }
  }

  action step = any {
    launchStep, reviseStep, disposeStep, terminateStep, useStep,
    commitRevisionStep, commitDisposeStep, finishDisposeStep, panicStep,
    deliverStep, redeliverStep, answerStep, giveUpStep, forgetStep,
  }

  /// 停止も失敗も起きない歩み。乱択では dispose と panic が先に選ばれやすく、revision の反映まで
  /// 進むトレースが 1% に満たないので、差し替えの規則はこちらでも検査する（--step reviseOnlyStep）。
  action reviseOnlyStep = any {
    launchStep, reviseStep, useStep, commitRevisionStep,
    deliverStep, redeliverStep, answerStep, giveUpStep, forgetStep,
  }

  // ---- 性質 ----

  def isLiveFor(grant: GrantUri, holder: Did): bool =
    check(endpoints.get(grant.resource.issuer).issuer, grant, holder) == Passed(grant.resource)

  /// 寿命の安全性：動いている activation が持っている grant は、失効していない。
  val heldGrantsAreLive = forced or DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key => {
      val hosted = endpoints.get(did).hosted.get(key)
      hosted.orphaned or usable(hosted).forall(grant => isLiveFor(grant, did))
    }))

  /// 寿命の安全性：応答を待っている種別のメソッドが使う grant は、失効していない。
  val pendingUsesAreLive = forced or DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key =>
      endpoints.get(did).hosted.get(key).orphaned or pendingUses(endpoints.get(did), key).forall(grant => isLiveFor(grant, did))))

  /// 子が動かしている activation には、それを起動した親がいる。
  val everyHostedHasParent = forced or DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key =>
      endpoints.get(did).hosted.get(key).orphaned or (
        if (endpoints.get(key.parent).started.has(key.activation)) endpoints.get(key.parent).started.get(key.activation).child == did
        else false)))

  /// 親が閉じた引数は、子がもう持っていない。
  val releasedArgumentsAreNotHeld = forced or DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key => {
      val hosted = endpoints.get(did).hosted.get(key)
      val parent = endpoints.get(key.parent)
      hosted.orphaned or not(parent.started.has(key.activation)) or
        usable(hosted).subseteq(parent.started.get(key.activation).arguments.map(argument => argument.grant))
    }))

  /// これ以上、プロトコルの側から進めることがない。
  val quiet = DIDS.forall(did => {
    val endpoint = endpoints.get(did)
    and {
      endpoint.outbox.keys().forall(id => endpoint.outbox.get(id).delivery != Pending),
      endpoint.hosted.keys().forall(key => {
        val hosted = endpoint.hosted.get(key)
        and {
          not(hosted.status == Disposing and not(hosted.disposeCommitted)),
          not(mayFinishDispose(endpoint, key, WAITS_FOR_USES)),
          not(hosted.status == Working and hosted.latestRevision > hosted.appliedRevision),
        }
      }),
    }
  })

  /// 待っているものが残っていない。
  val settled = DIDS.forall(did => {
    val endpoint = endpoints.get(did)
    and {
      endpoint.hosted.keys().forall(key => endpoint.hosted.get(key).status != Disposing),
      endpoint.started.keys().forall(activation => {
        val row = endpoint.started.get(activation)
        and {
          row.initialized,
          not(row.disposeRequested),
          row.panicked or row.acknowledgedRevision == row.preparedRevision,
        }
      }),
    }
  })

  /// 停止性の代わり：送るものも反映するものもなくなったとき、親は何も待っていない。
  val quietMeansSettled = forced or not(quiet) or settled

  val safety = and {
    heldGrantsAreLive, pendingUsesAreLive, everyHostedHasParent, releasedArgumentsAreNotHeld, quietMeansSettled,
  }

  // ---- 到達できることの確認（--observation で使う） ----

  pure def reportedDisposed(endpoint: Endpoint): Set[int] =
    endpoint.outbox.keys().filter(id => {
      pure val entry = endpoint.outbox.get(id)
      entry.delivery == Answered(Done) and (match entry.message {
        | Report(report) => report.event == Disposed
        | _ => false
      })
    })

  val grandchildEnded = DIDS.exists(did =>
    reportedDisposed(endpoints.get(did)).exists(id => endpoints.get(did).outbox.get(id).receiver != OPERATOR))
  val revisionAcknowledged = DIDS.exists(did =>
    endpoints.get(did).started.keys().exists(activation => endpoints.get(did).started.get(activation).acknowledgedRevision > 0))
  val grantRevokedRemotely = DIDS.exists(did =>
    endpoints.get(did).outbox.keys().exists(id => {
      val entry = endpoints.get(did).outbox.get(id)
      entry.delivery == Answered(Done) and (match entry.message { | Revoke(_) => true | _ => false })
    }))
  val quietAfterWork = quiet and DIDS.exists(did => reportedDisposed(endpoints.get(did)) != Set())
  val revisionApplied = DIDS.exists(did =>
    endpoints.get(did).hosted.keys().exists(key => endpoints.get(did).hosted.get(key).appliedRevision > 0))
  val someonePanicked = DIDS.exists(did =>
    endpoints.get(did).started.keys().exists(activation => endpoints.get(did).started.get(activation).panicked))
}

/// 仕様どおりの設定。
module protocolSound {
  import protocolModel(WAITS_FOR_USES = true, FORCES = false).* from "./protocolModel"
}

/// 送信の完了を待たずに報告する設定。pendingUsesAreLive が破れることを確かめるために置く。
module protocolWithoutWaiting {
  import protocolModel(WAITS_FOR_USES = false, FORCES = false).* from "./protocolModel"
}

/// 運用者が強制終了を使う設定。寿命の安全性は保証されないので、到達の確認にだけ使う。
module protocolForced {
  import protocolModel(WAITS_FOR_USES = true, FORCES = true).* from "./protocolModel"
}
