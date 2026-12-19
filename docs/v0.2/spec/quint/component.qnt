// -*- mode: Bluespec; -*-
/// Component 層。activation の起動・引数の差し替え・停止と、引数として渡した grant の寿命。
///
/// 一つのエンドポイントの状態と、その上の操作を定める。操作は三種類ある。
///   - 上の層が呼ぶもの（start、revise、dispose、terminate、commitRevision、commitDispose、panic）
///   - 届いたリクエストの処理（handle）
///   - 届いた応答の処理（receiveAnswer）
///
/// このモデルが省いているもの：
///   - 型引数と引数の値の構造。引数は grant の集合として扱う。
///   - grant/derive の往復。引数の grant は、呼ぶ前に用意されているものとする。
///   - 自分の component を、grant を介さずに起動すること。
module component {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"

  pure val UNKNOWN_ACTIVATION = 1201
  pure val FAULTED = 1202

  /// 子から見た activation の名前。親が違えば、同じ番号でも別の activation である。
  type ActivationKey = { parent: Did, activation: int }

  type Event = Revised(int) | Disposed | Panicked

  type Message =
    | Init({ component: GrantUri, activation: int, arguments: Set[GrantUri] })
    | Revise({ activation: int, revision: int, arguments: Set[GrantUri] })
    | Dispose(int)
    | Report({ activation: int, event: Event })
    | Revoke(GrantUri)
    // 種別のメソッド（sink/emit など）。
    | Use(GrantUri)

  type Answer = Done | Declined(int)

  type HostedStatus = Working | Faulted | Disposing

  /// 子として動かしている activation。
  type Hosted = {
    component: GrantUri,
    appliedRevision: int,
    // 受け取ったうち最も新しい revision。applied と違う間は、上の層の反映を待っている。
    latestRevision: int,
    latestArguments: Set[GrantUri],
    // 反映済みの revision と、その後に受け取ったすべての revision の引数。
    // 飛ばした revision の引数も、次の反映を報告するまでは使えるので、ここに残る。
    heldArguments: Set[GrantUri],
    status: HostedStatus,
    disposeCommitted: bool,
    // 親に 1201 を返され、報告する相手がいない。
    orphaned: bool,
  }

  /// 引数に渡した grant の出どころ。
  type Source = Own(Resource) | Borrowed(GrantUri)

  type Argument = {
    source: Source,
    // 子を holder として用意した grant。
    grant: GrantUri,
    // この grant を含む revision のうち最も新しいもの。
    lastRevision: int,
  }

  /// 親として起動した activation。
  type Started = {
    child: Did,
    component: GrantUri,
    spawnedBy: Set[ActivationKey],
    // init に終わりの応答（受理）を受け取った。それまでは revise・dispose を送らない。
    initialized: bool,
    preparedRevision: int,
    sentRevision: int,
    acknowledgedRevision: int,
    // 子がまだ手放していない引数。
    arguments: Set[Argument],
    disposeRequested: bool,
    disposeSent: bool,
    panicked: bool,
  }

  type Delivery = Pending | Answered(Answer) | Abandoned

  type Outgoing = {
    receiver: Did,
    message: Message,
    // どの activation の代わりに送ったか。
    owner: Option[ActivationKey],
    // 完了するまで送り続ける（activation/* と、寿命の規則による grant/revoke）。
    persistent: bool,
    delivery: Delivery,
  }

  type Endpoint = {
    self: Did,
    issuer: Issuer,
    rootGrants: Set[GrantUri],
    hosted: ActivationKey -> Hosted,
    started: int -> Started,
    outbox: int -> Outgoing,
    next: int,
  }

  // ---- 共通の部品 ----

  pure def enqueue(endpoint: Endpoint, receiver: Did, message: Message, owner: Option[ActivationKey], persistent: bool): Endpoint = {
    ...endpoint,
    outbox: endpoint.outbox.put(endpoint.next, { receiver: receiver, message: message, owner: owner, persistent: persistent, delivery: Pending }),
    next: endpoint.next + 1,
  }

  /// 引数の grant を閉じる。自分が発行したものは失効させ、derive させたものは issuer に revoke を送る。
  pure def close(endpoint: Endpoint, arguments: Set[Argument]): Endpoint =
    arguments.fold(endpoint, (current, argument) =>
      match argument.source {
        | Own(_) => { ...current, issuer: revokeLocally(current.issuer, argument.grant.grant) }
        | Borrowed(_) => current.enqueue(argument.grant.resource.issuer, Revoke(argument.grant), None, true)
      })

  pure def spawnedFrom(endpoint: Endpoint, key: ActivationKey): Set[int] =
    endpoint.started.keys().filter(activation => endpoint.started.get(activation).spawnedBy.contains(key))

  /// activation が使ってよい grant。反映を終えるまでは、それまでに受け取った引数をすべて使ってよい。
  pure def usable(hosted: Hosted): Set[GrantUri] = hosted.heldArguments

  /// 最新の revision を反映したときに手放す grant。
  pure def closing(hosted: Hosted): Set[GrantUri] = hosted.heldArguments.exclude(hosted.latestArguments)

  /// activation が、新しい送信や起動を行える状態である。
  pure def mayAct(hosted: Hosted): bool =
    match hosted.status {
      | Working => true
      | Faulted => false
      | Disposing => not(hosted.disposeCommitted)
    }

  /// activation の代わりに送り、まだ応答のない種別のメソッドが使っている grant。
  pure def pendingUses(endpoint: Endpoint, key: ActivationKey): Set[GrantUri] =
    endpoint.outbox.keys().map(id => {
      pure val entry = endpoint.outbox.get(id)
      if (entry.owner == Some(key) and entry.delivery == Pending)
        match entry.message {
          | Use(grant) => Set(grant)
          | _ => Set()
        }
      else Set()
    }).flatten()

  // ---- 親の側：上の層が呼ぶ操作 ----

  /// init の受理を待っていた revise・dispose を送る。
  pure def flush(endpoint: Endpoint, activation: int): Endpoint = {
    pure val row = endpoint.started.get(activation)
    if (not(row.initialized)) endpoint
    else if (row.disposeRequested)
      if (row.disposeSent) endpoint
      else { ...endpoint, started: endpoint.started.set(activation, { ...row, disposeSent: true }) }
        .enqueue(row.child, Dispose(activation), None, true)
    else if (row.preparedRevision > row.sentRevision)
      { ...endpoint, started: endpoint.started.set(activation, { ...row, sentRevision: row.preparedRevision }) }
        .enqueue(row.child, Revise({
          activation: activation,
          revision: row.preparedRevision,
          arguments: row.arguments.filter(argument => argument.lastRevision == row.preparedRevision).map(argument => argument.grant),
        }), None, true)
    else endpoint
  }

  pure def start(endpoint: Endpoint, spawnedBy: Set[ActivationKey], component: GrantUri, arguments: Set[Argument]): Endpoint = {
    pure val activation = endpoint.next
    pure val registered = {
      ...endpoint,
      next: endpoint.next + 1,
      started: endpoint.started.put(activation, {
        child: component.resource.issuer,
        component: component,
        spawnedBy: spawnedBy,
        initialized: false,
        preparedRevision: 0,
        sentRevision: 0,
        acknowledgedRevision: 0,
        arguments: arguments,
        disposeRequested: false,
        disposeSent: false,
        panicked: false,
      }),
    }
    registered.enqueue(component.resource.issuer, Init({
      component: component,
      activation: activation,
      arguments: arguments.map(argument => argument.grant),
    }), None, true)
  }

  /// 新しい revision を用意する。arguments は新しい引数のすべてで、lastRevision は新しい revision の番号である。
  pure def revise(endpoint: Endpoint, activation: int, arguments: Set[Argument]): Endpoint = {
    pure val row = endpoint.started.get(activation)
    pure val carried = arguments.map(argument => argument.grant)
    pure val leaving = row.arguments.filter(argument => not(carried.contains(argument.grant)))
    flush({
      ...endpoint,
      started: endpoint.started.set(activation, {
        ...row,
        preparedRevision: row.preparedRevision + 1,
        arguments: leaving.union(arguments),
      }),
    }, activation)
  }

  pure def dispose(endpoint: Endpoint, activation: int): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else flush({
      ...endpoint,
      started: endpoint.started.setBy(activation, row => { ...row, disposeRequested: true }),
    }, activation)

  /// 強制終了。子の応答を待たずに行を消し、引数の grant を閉じる。
  pure def terminate(endpoint: Endpoint, activation: int): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else close({ ...endpoint, started: endpoint.started.without(activation) }, endpoint.started.get(activation).arguments)

  // ---- 子の側：上の層が呼ぶ操作 ----

  pure def panic(endpoint: Endpoint, key: ActivationKey): Endpoint = {
    pure val faulted = { ...endpoint, hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, status: Faulted }) }
    pure val cancelled = spawnedFrom(faulted, key).fold(faulted, (current, activation) => dispose(current, activation))
    cancelled.enqueue(key.parent, Report({ activation: key.activation, event: Panicked }), None, true)
  }

  /// 手放す grant を、自分が起動した activation がまだ持っている（条件 I3 の違反）。
  pure def stillLent(endpoint: Endpoint, key: ActivationKey, leaving: Set[GrantUri]): bool =
    spawnedFrom(endpoint, key).exists(activation => {
      pure val row = endpoint.started.get(activation)
      leaving.contains(row.component) or row.arguments.exists(argument =>
        match argument.source {
          | Borrowed(grant) => leaving.contains(grant)
          | Own(_) => false
        })
    })

  /// 上の層が、最新の revision の反映を終えたと宣言する。
  pure def commitRevision(endpoint: Endpoint, key: ActivationKey): Endpoint = {
    pure val hosted = endpoint.hosted.get(key)
    if (stillLent(endpoint, key, closing(hosted))) panic(endpoint, key)
    else {
      ...endpoint,
      hosted: endpoint.hosted.set(key, {
        ...hosted,
        appliedRevision: hosted.latestRevision,
        heldArguments: hosted.latestArguments,
      }),
    }.enqueue(key.parent, Report({ activation: key.activation, event: Revised(hosted.latestRevision) }), None, true)
  }

  /// 上の層が、解放処理を終えたと宣言する。残っている子孫に dispose を送る。
  pure def commitDispose(endpoint: Endpoint, key: ActivationKey): Endpoint = {
    pure val committed = { ...endpoint, hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, disposeCommitted: true }) }
    spawnedFrom(committed, key).fold(committed, (current, activation) => dispose(current, activation))
  }

  /// 子孫がすべて終わったら、activation を終えて親に報告する。
  pure def finishDispose(endpoint: Endpoint, key: ActivationKey): Endpoint = {
    pure val removed = { ...endpoint, hosted: endpoint.hosted.without(key) }
    if (endpoint.hosted.get(key).orphaned) removed
    else removed.enqueue(key.parent, Report({ activation: key.activation, event: Disposed }), None, true)
  }

  // ---- 届いたリクエストの処理 ----

  type Handled = { endpoint: Endpoint, answer: Answer }

  pure def handleInit(endpoint: Endpoint, sender: Did, component: GrantUri, activation: int, arguments: Set[GrantUri], accepts: bool): Handled = {
    pure val key = { parent: sender, activation: activation }
    if (endpoint.hosted.has(key)) { endpoint: endpoint, answer: Done }
    else match check(endpoint.issuer, component, sender) {
      | Denied(code) => { endpoint: endpoint, answer: Declined(code) }
      | Passed(target) =>
          if (target.kind != "component") { endpoint: endpoint, answer: Declined(NO_METHOD) }
          else if (not(accepts)) { endpoint: endpoint, answer: Declined(INVALID_PARAMS) }
          else {
            endpoint: {
              ...endpoint,
              hosted: endpoint.hosted.put(key, {
                component: component,
                appliedRevision: 0,
                latestRevision: 0,
                latestArguments: arguments,
                heldArguments: arguments,
                status: Working,
                disposeCommitted: false,
                orphaned: false,
              }),
            },
            answer: Done,
          }
    }
  }

  pure def handleRevise(endpoint: Endpoint, sender: Did, activation: int, revision: int, arguments: Set[GrantUri]): Handled = {
    pure val key = { parent: sender, activation: activation }
    match endpoint.hosted.lookup(key) {
      | None => { endpoint: endpoint, answer: Declined(UNKNOWN_ACTIVATION) }
      | Some(hosted) =>
          match hosted.status {
            | Faulted => { endpoint: endpoint, answer: Declined(FAULTED) }
            | Disposing => { endpoint: endpoint, answer: Done }
            | Working =>
                if (revision <= hosted.latestRevision) { endpoint: endpoint, answer: Done }
                else {
                  endpoint: { ...endpoint, hosted: endpoint.hosted.set(key, {
                    ...hosted,
                    latestRevision: revision,
                    latestArguments: arguments,
                    heldArguments: hosted.heldArguments.union(arguments),
                  }) },
                  answer: Done,
                }
          }
    }
  }

  pure def handleDispose(endpoint: Endpoint, sender: Did, activation: int): Handled = {
    pure val key = { parent: sender, activation: activation }
    match endpoint.hosted.lookup(key) {
      | None => { endpoint: endpoint, answer: Declined(UNKNOWN_ACTIVATION) }
      | Some(hosted) => {
          endpoint: { ...endpoint, hosted: endpoint.hosted.set(key, { ...hosted, status: Disposing }) },
          answer: Done,
        }
    }
  }

  pure def handleReport(endpoint: Endpoint, sender: Did, activation: int, event: Event): Handled =
    match endpoint.started.lookup(activation) {
      | None => { endpoint: endpoint, answer: Declined(UNKNOWN_ACTIVATION) }
      | Some(row) =>
          if (row.child != sender) { endpoint: endpoint, answer: Declined(UNKNOWN_ACTIVATION) }
          else match event {
            | Revised(revision) =>
                if (revision > row.sentRevision) { endpoint: endpoint, answer: Declined(INVALID_PARAMS) }
                else {
                  pure val acknowledged = maximum(row.acknowledgedRevision, revision)
                  pure val released = row.arguments.filter(argument => argument.lastRevision < acknowledged)
                  {
                    endpoint: close({
                      ...endpoint,
                      started: endpoint.started.set(activation, {
                        ...row,
                        acknowledgedRevision: acknowledged,
                        arguments: row.arguments.exclude(released),
                      }),
                    }, released),
                    answer: Done,
                  }
                }
            | Panicked => {
                endpoint: { ...endpoint, started: endpoint.started.set(activation, { ...row, panicked: true }) },
                answer: Done,
              }
            | Disposed => {
                endpoint: close({ ...endpoint, started: endpoint.started.without(activation) }, row.arguments),
                answer: Done,
              }
          }
    }

  pure def handleRevoke(endpoint: Endpoint, sender: Did, grant: GrantUri): Handled = {
    pure val revoked = revoke(endpoint.issuer, grant, sender)
    match revoked.failure {
      | Some(code) => { endpoint: endpoint, answer: Declined(code) }
      | None => { endpoint: { ...endpoint, issuer: revoked.issuer }, answer: Done }
    }
  }

  pure def handleUse(endpoint: Endpoint, sender: Did, grant: GrantUri): Handled =
    match check(endpoint.issuer, grant, sender) {
      | Denied(code) => { endpoint: endpoint, answer: Declined(code) }
      | Passed(target) =>
          if (target.kind == "component") { endpoint: endpoint, answer: Declined(NO_METHOD) }
          else { endpoint: endpoint, answer: Done }
    }

  pure def handle(endpoint: Endpoint, sender: Did, message: Message, accepts: bool): Handled =
    match message {
      | Init(init) => handleInit(endpoint, sender, init.component, init.activation, init.arguments, accepts)
      | Revise(change) => handleRevise(endpoint, sender, change.activation, change.revision, change.arguments)
      | Dispose(activation) => handleDispose(endpoint, sender, activation)
      | Report(report) => handleReport(endpoint, sender, report.activation, report.event)
      | Revoke(grant) => handleRevoke(endpoint, sender, grant)
      | Use(grant) => handleUse(endpoint, sender, grant)
    }

  // ---- 届いた応答の処理 ----

  pure def initAnswered(endpoint: Endpoint, activation: int, answer: Answer): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else match answer {
      | Done => flush({ ...endpoint, started: endpoint.started.setBy(activation, row => { ...row, initialized: true }) }, activation)
      | Declined(_) => close({ ...endpoint, started: endpoint.started.without(activation) }, endpoint.started.get(activation).arguments)
    }

  /// 報告に 1201 が返ったら、親はもうこの activation を知らない。自分で終わらせる。
  pure def reportAnswered(endpoint: Endpoint, key: ActivationKey, answer: Answer): Endpoint =
    if (answer == Declined(UNKNOWN_ACTIVATION) and endpoint.hosted.has(key))
      { ...endpoint, hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, status: Disposing, orphaned: true }) }
    else endpoint

  pure def receiveAnswer(endpoint: Endpoint, id: int, answer: Answer): Endpoint =
    match endpoint.outbox.lookup(id) {
      | None => endpoint
      | Some(entry) =>
          if (entry.delivery != Pending) endpoint
          else {
            pure val recorded = { ...endpoint, outbox: endpoint.outbox.set(id, { ...entry, delivery: Answered(answer) }) }
            match entry.message {
              | Init(init) => initAnswered(recorded, init.activation, answer)
              | Report(report) => reportAnswered(recorded, { parent: entry.receiver, activation: report.activation }, answer)
              | _ => recorded
            }
          }
    }
}
