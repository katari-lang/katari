// -*- mode: Bluespec; -*-
/// リソース層と Component 層の検査用のモデル。
///
/// エンドポイント a・b・c が、それぞれ component を一つと sink を一つ持つ。a は運用者として
/// 三つの component への root grant を持ち、instance の木の根を起動する。instance は
/// 受け取った grant を使い、子を起動し、引数を差し替え、止める。
///
/// RPC 層は、rpcModel で確かめた性質に置き換えてある。
///   - リクエストは落ちず、重複し、順序が入れ替わる。
///   - 受信者は同じ (Sender, id) を一度だけ処理し、再送には記録した応答を返す。
///   - 送り続けるリクエストは保持期間を過ぎても届くので、受信者は記録を忘れて処理し直しうる。
///     ただし、送信者が応答を受け取った後は処理し直さない（rpcModel の notProcessedAfterDelivery）。
///   - 送り続けないリクエストは、応答を待たずに諦めうる。諦めた後に届くこともある。
///
/// 検査の一覧は simulations.json にあり、pnpm run spec:simulate で実行する。
module protocolModel {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"
  import component.* from "./component"

  /// 手放す grant を使う送信に応答が返るまで、revised・disposed の報告を待つ。
  const WAITS_FOR_USES: bool
  /// 提供者は再処理時にも委譲者が決めた番号で登録する。
  const STABLE_GRANT_IDS: bool
  /// 運用者が強制終了を使い、issuer が root grant を失効させる。
  const FORCES: bool

  pure val DIDS = Set("a", "b", "c")
  pure val OPERATOR = "a"

  pure def sinkOf(did: Did): Resource = { issuer: did, kind: "sink", resourceId: "events" }
  pure def componentOf(did: Did): Resource = { issuer: did, kind: "component", resourceId: "main" }

  var endpoints: Did -> Endpoint
  /// RPC 層の記録：受信者ごとの、処理済みの (Sender, id) と応答。
  var answered: Did -> ((Did, int) -> Answer)
  var responses: Set[{ receiver: Did, id: int, answer: Answer }]
  /// 強制終了した当事者と、強制的に閉じた権限の枝だけを例外にする。
  var forced: { instances: Set[InstanceKey], grants: Set[GrantUri] }

  pure val initialEndpoints: Did -> Endpoint = DIDS.mapBy(did => {
    self: did,
    issuer: issue(emptyIssuer(did), componentOf(did), OPERATOR).issuer,
    rootGrants: if (did == OPERATOR) DIDS.map(each => grantUri(componentOf(each), each, 1)) else Set(),
    hosted: Map(), closedInstances: Set(), lastEnd: None, lastRejection: None,
    started: Map(),
    outbox: Map(),
    next: 1,
  })

  action init = all {
    endpoints' = initialEndpoints,
    answered' = DIDS.mapBy(_ => Map()),
    responses' = Set(),
    forced' = { instances: Set(), grants: Set() },
  }

  // ---- 上の層の操作 ----

  pure def sourcesFor(endpoint: Endpoint, spawnedBy: Set[InstanceKey]): Set[Source] =
    offered(endpoint, spawnedBy).map(grant => Borrowed(grant)).union(Set(Own(sinkOf(endpoint.self))))

  pure def actors(endpoint: Endpoint): Set[InstanceKey] =
    endpoint.hosted.keys().filter(key => mayAct(endpoint.hosted.get(key)))

  action launchStep = {
    nondet did = oneOf(DIDS)
    nondet spawnedBy = oneOf(actors(endpoints.get(did)).powerset().filter(chosen => chosen.size() <= 2))
    nondet component = oneOf(offered(endpoints.get(did), spawnedBy).filter(grant => grant.resource.kind == "component"))
    nondet sources = oneOf(sourcesFor(endpoints.get(did), spawnedBy).powerset())
    all {
      endpoints.get(did).started.keys().size() < 2,
      spawnedBy != Set() or did == OPERATOR,
      endpoints' = endpoints.setBy(did, current => start(current, spawnedBy, component, sources)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  /// 上の層が子を操作できる。木の根は運用者が、それ以外は起動した instance が操作する。
  pure def mayDirect(endpoint: Endpoint, instanceId: int): bool =
    endpoint.started.get(instanceId).spawnedBy.forall(key =>
      if (endpoint.hosted.has(key)) mayAct(endpoint.hosted.get(key)) else false)

  action reviseStep = {
    nondet did = oneOf(DIDS)
    nondet instanceId = oneOf(endpoints.get(did).started.keys().filter(each =>
      mayDirect(endpoints.get(did), each)
        and not(endpoints.get(did).started.get(each).disposeRequested)
        and endpoints.get(did).started.get(each).sentRevision < 2))
    nondet sources = oneOf(sourcesFor(endpoints.get(did), endpoints.get(did).started.get(instanceId).spawnedBy).powerset())
    all {
      endpoints' = endpoints.setBy(did, current => revise(current, instanceId, sources)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action disposeStep = {
    nondet did = oneOf(DIDS)
    nondet instanceId = oneOf(endpoints.get(did).started.keys().filter(each =>
      mayDirect(endpoints.get(did), each) and not(endpoints.get(did).started.get(each).disposeRequested)))
    all {
      endpoints' = endpoints.setBy(did, current => dispose(current, instanceId)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action terminateStep = {
    nondet did = oneOf(DIDS)
    nondet instanceId = oneOf(endpoints.get(did).started.keys())
    all {
      FORCES,
      endpoints' = endpoints.setBy(did, current => terminate(current, instanceId)),
      forced' = {
        instances: forced.instances.union(Set({ parent: did, instanceId: instanceId })),
        grants: forced.grants.union(endpoints.get(did).started.get(instanceId).arguments.map(argument => argument.grant)),
      },
      answered' = answered, responses' = responses,
    }
  }

  /// issuer が、運用者に渡した root grant を失効させる。そこから派生した grant も、すべて失効する。
  action revokeRootStep = {
    nondet did = oneOf(DIDS)
    all {
      FORCES,
      endpoints' = endpoints.setBy(did, current => { ...current, issuer: revokeLocally(current.issuer, { grantor: did, grantId: 1 }) }),
      forced' = { ...forced, grants: forced.grants.union(Set(grantUri(componentOf(did), did, 1))) },
      answered' = answered, responses' = responses,
    }
  }

  action useStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(actors(endpoints.get(did)))
    nondet grant = oneOf(usable(endpoints.get(did).hosted.get(key)).filter(each => each.resource.kind != "component"))
    nondet staged = oneOf(Set(false, true))
    all {
      pendingUses(endpoints.get(did), key).size() < 2,
      endpoints' = endpoints.setBy(did, current =>
        if (staged) prepareEmit(current, key, grant)
        else current.enqueue(grant.resource.issuer, Use(grant), Some(key))),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action commitRevisionStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(endpoints.get(did).hosted.keys().filter(each => {
      val hosted = endpoints.get(did).hosted.get(each)
      if (WAITS_FOR_USES) hosted.status == Working and hosted.latestRevision > hosted.appliedRevision and not(hosted.waitingForUses)
      else hosted.status == Working and hosted.latestRevision > hosted.appliedRevision
    }))
    all {
      endpoints' = endpoints.setBy(did, current =>
        if (WAITS_FOR_USES) commitRevision(current, key, current.hosted.get(key).latestRevision)
        else applyRevision(current, key, current.hosted.get(key).latestRevision)),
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

  pure def finishes(endpoint: Endpoint, key: InstanceKey, waits: bool): bool =
    if (waits) mayFinishDispose(endpoint, key)
    else and {
      endpoint.hosted.get(key).status == Disposing,
      endpoint.hosted.get(key).disposeCommitted,
      endpoint.hosted.get(key).released,
      spawnedFrom(endpoint, key) == Set(),
    }

  action finishDisposeStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(endpoints.get(did).hosted.keys().filter(each => finishes(endpoints.get(did), each, WAITS_FOR_USES)))
    all {
      endpoints' = endpoints.setBy(did, current => finishDispose(current, key)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  action panicStep = {
    nondet did = oneOf(DIDS)
    nondet key = oneOf(actors(endpoints.get(did)))
    all {
      endpoints' = endpoints.setBy(did, current => panic(current, key)),
      answered' = answered, responses' = responses, forced' = forced,
    }
  }

  // ---- 網と RPC 層 ----

  /// component が init・revise を受け付けるか。同じリクエストには同じ答えを返す。
  pure def accepts(message: Message): bool =
    match message {
      | Init(request) => request.arguments.size() <= 2
      | Revise(request) => request.arguments.size() <= 2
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
      val target = endpoints.get(receiver)
      // 対照だけで、登録済みの derive を再処理するとき別の未使用番号を振る。
      val message = match entry.message {
        | Derive(request) =>
            if (STABLE_GRANT_IDS or not(target.issuer.grants.has(derivedUri(sender, request).key))) entry.message
            else Derive({ ...request, grantId: 900000 + target.issuer.grants.keys().size() })
        | _ => entry.message
      }
      val handled = handle(target, sender, message, accepts(message))
      all {
        endpoints' = endpoints.set(receiver, handled.endpoint),
        answered' = answered.setBy(receiver, records => records.put((sender, id), handled.answer)),
        responses' = responses.union(Set({ receiver: sender, id: id, answer: handled.answer })),
        forced' = forced,
      }
    }
  }

  /// 個々の PATCH は transferModel で扱う。ここでは最初の送信か中断までを一歩にまとめる。
  action preparationStep = {
    nondet did = oneOf(DIDS)
    nondet id = oneOf(endpoints.get(did).outbox.keys().filter(each => endpoints.get(did).outbox.get(each).delivery == Preparing))
    nondet cancel = oneOf(Set(false, true))
    all {
      endpoints' = endpoints.setBy(did, current => finishPreparation(current, id, cancel)),
      answered' = answered, responses' = responses, forced' = forced,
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
    nondet id = oneOf(endpoints.get(sender).outbox.keys().filter(each => {
      val delivery = endpoints.get(sender).outbox.get(each).delivery
      not(outstanding(delivery)) and delivery != Cancelled
    }))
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
      endpoints' = endpoints.setBy(did, current => abandon(current, id)),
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

  /// 網の歩み。乱択のシミュレーションで話が先に進むように、届くことと応答することを多めに選ばせる。
  action networkStep = any {
    deliverStep, answerStep, deliverStep, answerStep, deliverStep, answerStep,
    preparationStep, redeliverStep, giveUpStep, forgetStep,
  }

  action step = any {
    launchStep, reviseStep, disposeStep, terminateStep, revokeRootStep, useStep,
    commitRevisionStep, commitDisposeStep, finishDisposeStep, panicStep,
    networkStep, networkStep, networkStep, networkStep,
  }

  /// 停止も失敗も起きない歩み。乱択では dispose と panic が先に選ばれやすく、revision の反映まで
  /// 進むトレースが少ないので、差し替えの規則はこちらでも検査する。
  action reviseOnlyStep = any { launchStep, reviseStep, useStep, commitRevisionStep, networkStep, networkStep, networkStep }

  /// 失敗の起きない歩み。起動から停止までの流れを、panic に遮られずに検査する。
  action calmStep = any {
    launchStep, reviseStep, disposeStep, useStep,
    commitRevisionStep, commitDisposeStep, finishDisposeStep,
    networkStep, networkStep, networkStep,
  }

  /// 上の層が新しいことを始めない歩み。始まっていることを、最後まで進める。
  action drainStep = any {
    commitRevisionStep, commitDisposeStep, finishDisposeStep,
    preparationStep, deliverStep, answerStep, giveUpStep,
  }

  // ---- 性質 ----

  def isLiveFor(grant: GrantUri, holder: Did): bool =
    check(endpoints.get(grant.resource.issuer).issuer, grant, holder) == Passed(grant.resource)

  def forciblyClosed(grant: GrantUri): bool = {
    val table = endpoints.get(grant.resource.issuer).issuer.grants
    forced.grants.contains(grant) or (table.has(grant.key) and
      table.get(grant.key).ancestors.exists(key => forced.grants.contains({ resource: grant.resource, key: key })))
  }

  /// 寿命の安全性：動いている instance が持っている grant は、失効していない。
  val heldGrantsAreLive = DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key =>
      usable(endpoints.get(did).hosted.get(key)).forall(grant => isLiveFor(grant, did) or forciblyClosed(grant))))

  /// 寿命の安全性：応答を待っている種別のメソッドが使う grant は、失効していない。
  val pendingUsesAreLive = DIDS.forall(did =>
    endpoints.get(did).outbox.keys().forall(id => {
      val entry = endpoints.get(did).outbox.get(id)
      not(outstanding(entry.delivery)) or (match entry.message {
        | Use(grant) => isLiveFor(grant, did) or forciblyClosed(grant)
        | _ => true
      })
    }))

  /// 子が動かしている instance には、それを起動した親がいる。
  val everyHostedHasParent = DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key =>
      if (endpoints.get(key.parent).started.has(key.instanceId)) endpoints.get(key.parent).started.get(key.instanceId).child == did
      else forced.instances.contains(key)))

  /// 親が閉じた引数は、子がもう持っていない。
  val releasedArgumentsAreNotHeld = DIDS.forall(did =>
    endpoints.get(did).hosted.keys().forall(key => {
      val parent = endpoints.get(key.parent)
      not(parent.started.has(key.instanceId)) or
        usable(endpoints.get(did).hosted.get(key)).subseteq(grantsOf(parent.started.get(key.instanceId).arguments))
    }))

  /// 親は、送っていない revision の反映を受け取らない。
  val acknowledgedWasSent = DIDS.forall(did =>
    endpoints.get(did).started.keys().forall(instanceId => {
      val row = endpoints.get(did).started.get(instanceId)
      row.acknowledgedRevision <= maximum(row.sentRevision, 0)
    }))

  /// これ以上、プロトコルの側から進めることがない。
  val quiet = DIDS.forall(did => {
    val endpoint = endpoints.get(did)
    and {
      endpoint.outbox.keys().forall(id => not(outstanding(endpoint.outbox.get(id).delivery))),
      endpoint.hosted.keys().forall(key => {
        val hosted = endpoint.hosted.get(key)
        and {
          not(hosted.status == Disposing and not(hosted.disposeCommitted)),
          not(finishes(endpoint, key, WAITS_FOR_USES)),
          not(hosted.status == Working and hosted.latestRevision > hosted.appliedRevision),
        }
      }),
    }
  })

  /// 待っているものが残っていない。
  /// 親が強制終了した instance（孤児）は数えない。孤児は自動では片付かず、運用者が片付ける。
  val settled = DIDS.forall(did => {
    val endpoint = endpoints.get(did)
    and {
      endpoint.hosted.keys().forall(key =>
        endpoint.hosted.get(key).status != Disposing or not(endpoints.get(key.parent).started.has(key.instanceId))),
      endpoint.started.keys().forall(instanceId => {
        val row = endpoint.started.get(instanceId)
        and {
          row.initialized,
          not(row.disposeRequested),
          not(row.panicked),
          not(row.unsent),
          row.acknowledgedRevision == row.sentRevision,
        }
      }),
    }
  })

  /// 停止性の代わり：送るものも反映するものもなくなったとき、誰も何も待っていない。
  /// 強制終了を使った後でも成り立つ。
  val quietMeansSettled = not(quiet) or settled

  /// grant を、誰かが引数として覚えている。
  def isTracked(grant: GrantUri): bool =
    DIDS.exists(did => endpoints.get(did).started.keys().exists(instanceId =>
      endpoints.get(did).started.get(instanceId).arguments.exists(argument => argument.registered and argument.grant == grant)))

  /// リークがない：送るものがなくなったとき、引数のために作った grant は、覚えられているか、失効している。
  /// 強制終了を使った後でも成り立つ。
  val quietMeansNoLeak = not(quiet) or DIDS.forall(did => {
    val issuer = endpoints.get(did).issuer
    issuer.grants.keys().forall(id => or {
      id == { grantor: did, grantId: 1 },
      not(isLive(issuer, id)),
      isTracked({ resource: issuer.grants.get(id).target, key: id }),
    })
  })

  val safety = and {
    heldGrantsAreLive, pendingUsesAreLive, everyHostedHasParent, releasedArgumentsAreNotHeld,
    acknowledgedWasSent, quietMeansSettled, quietMeansNoLeak,
  }

  // ---- 到達できることの確認（--observation で使う） ----

  def exchanged(matches: Message => bool, answers: Answer => bool): bool =
    DIDS.exists(did => endpoints.get(did).outbox.keys().exists(id => {
      val entry = endpoints.get(did).outbox.get(id)
      matches(entry.message) and (match entry.delivery {
        | Answered(given) => answers(given)
        | _ => false
      })
    }))

  val uploadCancelled = DIDS.exists(did => endpoints.get(did).outbox.keys().exists(id =>
    endpoints.get(did).outbox.get(id).delivery == Cancelled))

  val childEnded = exchanged(
    message => match message { | Report(report) => (match report.event { | Disposed(_) => true | _ => false }) | _ => false },
    answer => answer == Done)
  val revisionAcknowledged = DIDS.exists(did =>
    endpoints.get(did).started.keys().exists(instanceId => endpoints.get(did).started.get(instanceId).acknowledgedRevision > 0))
  val grantDerived = exchanged(
    message => match message { | Derive(_) => true | _ => false },
    answer => answer == Done)
  val deriveDenied = exchanged(
    message => match message { | Derive(_) => true | _ => false },
    answer => match answer { | Declined(_) => true | _ => false })
  val grantRevokedRemotely = exchanged(
    message => match message { | Revoke(_) => true | _ => false },
    answer => answer == Done)
  val initDeclined = exchanged(
    message => match message { | Init(_) => true | _ => false },
    answer => match answer { | Declined(_) => true | _ => false })
  val reviseDeclined = exchanged(
    message => match message { | Revise(_) => true | _ => false },
    answer => answer == Declined(INVALID_PARAMS))
  val someonePanicked = exchanged(
    message => match message { | Report(report) => (match report.event { | Panicked(_) => true | _ => false }) | _ => false },
    answer => answer == Done)
  val grandchildRunning = DIDS.exists(did =>
    endpoints.get(did).hosted.keys().exists(key => key.parent != OPERATOR))
  val quietAfterWork = quiet and childEnded
  /// ある程度の仕事が始まっている。
  val busy = DIDS.fold(0, (total, did) => total + endpoints.get(did).outbox.keys().size()) >= 15
}

/// 仕様どおりの設定。
module protocolSound {
  import protocolModel(WAITS_FOR_USES = true, STABLE_GRANT_IDS = true, FORCES = false).* from "./protocolModel"
}

/// 送信の完了を待たずに報告する設定。pendingUsesAreLive が破れることを確かめるために置く。
module protocolWithoutWaiting {
  import protocolModel(WAITS_FOR_USES = false, STABLE_GRANT_IDS = true, FORCES = false).* from "./protocolModel"
}

/// 提供者が再処理のたびに別の grant を作る設定。quietMeansNoLeak が破れることを確かめるために置く。
module protocolWithoutStableGrantIds {
  import protocolModel(WAITS_FOR_USES = true, STABLE_GRANT_IDS = false, FORCES = false).* from "./protocolModel"
}

/// 運用者が強制終了を使い、issuer が root grant を失効させる設定。寿命の安全性は保証されないが、
/// 止まらないこと（quietMeansSettled）とリークがないこと（quietMeansNoLeak）は成り立つ。
module protocolForced {
  import protocolModel(WAITS_FOR_USES = true, STABLE_GRANT_IDS = true, FORCES = true).* from "./protocolModel"
}

/// 途中から、上の層が新しいことを始めなくなる設定。送るものがなくなった状態（quiet）まで進むトレースを増やし、
/// quietMeansSettled と quietMeansNoLeak を実際に試すために置く。強制終了も含む。
module protocolSettling {
  import protocolModel(WAITS_FOR_USES = true, STABLE_GRANT_IDS = true, FORCES = true).* from "./protocolModel"

  var draining: bool

  action settlingInit = all { init, draining' = false }

  action settlingStep = any {
    all { not(draining), step, draining' = false },
    all { not(draining), step, draining' = false },
    all { not(draining), step, draining' = false },
    all { not(draining), busy, draining' = true, endpoints' = endpoints, answered' = answered, responses' = responses, forced' = forced },
    all { draining, drainStep, draining' = true },
  }

  /// 強制終了を使わずに、途中から始めなくなる歩み。
  action calmSettlingStep = any {
    all { not(draining), calmStep, draining' = false },
    all { not(draining), calmStep, draining' = false },
    all { not(draining), calmStep, draining' = false },
    all { not(draining), busy, draining' = true, endpoints' = endpoints, answered' = answered, responses' = responses, forced' = forced },
    all { draining, drainStep, draining' = true },
  }
}

/// 再処理のたびに別の grant を作る設定で、途中から始めなくなるもの。quietMeansNoLeak が破れることを確かめるために置く。
module protocolSettlingWithoutStableGrantIds {
  import protocolModel(WAITS_FOR_USES = true, STABLE_GRANT_IDS = false, FORCES = false).* from "./protocolModel"

  var draining: bool

  action settlingInit = all { init, draining' = false }

  action settlingStep = any {
    all { not(draining), calmStep, draining' = false },
    all { not(draining), calmStep, draining' = false },
    all { not(draining), calmStep, draining' = false },
    all { not(draining), busy, draining' = true, endpoints' = endpoints, answered' = answered, responses' = responses, forced' = forced },
    all { draining, drainStep, draining' = true },
  }
}
