// -*- mode: Bluespec; -*-
/// Component 層。activation の起動・引数の差し替え・停止と、引数として渡した grant の寿命。
///
/// 一つのエンドポイントの状態と、その上の操作を定める。操作は三種類ある。
///   - 上の層が呼ぶもの（start、revise、dispose、terminate、commitRevision、commitDispose、panic）
///   - 届いたリクエストの処理（handle）
///   - 届いた応答の処理（receiveAnswer）
///
/// component は、起動できる定義を表す種別である。メソッドを持たず、その grant が「起動してよい」という
/// 権限になる。activation は component の起動一回分で、所有者（親のエンドポイント）は一つである。
///
/// このモデルが省いているもの：
///   - 型引数と引数の値の構造。引数は grant の集合として扱う。
///   - grant/derive の項目をまとめて送ること。項目ごとに一つのリクエストとして扱う。
///   - 自分の component を、grant を介さずに起動すること。
module component {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"

  pure val UNKNOWN_ACTIVATION = 1201

  /// 子から見た activation の名前。親が違えば、同じ番号でも別の activation である。
  type ActivationKey = { parent: Did, activation: int }

  type Event = Revised(int) | Disposed | Panicked

  type Message =
    | Init({ component: GrantUri, activation: int, arguments: Set[GrantUri] })
    | Revise({ activation: int, revision: int, arguments: Set[GrantUri] })
    | Dispose(int)
    | Report({ activation: int, event: Event })
    | Derive({ grant: GrantUri, holder: Did, label: int })
    | Revoke(GrantUri)
    // 種別のメソッド（sink/emit など）。
    | Use(GrantUri)

  type Answer = Done | Declined(int) | Granted(GrantUri)

  /// 子として動かしている activation の状態。終わったら行を消す。
  ///   Working ──dispose を受ける／panic／親に 1201 を返される──▶ Disposing ──▶ 終了
  /// Disposing から終了に進むのは、子孫と送信が終わり、かつ親が dispose を送ってきた後である。
  /// 終わらせるのは所有者だけ、という原則を保つためで、panic した activation も、後片付けは自分で始めるが、
  /// 終了の報告は親の dispose を待つ。親は、init に受理の応答を受け取るまで dispose を送らないので、
  /// 親が init を送り続けている間に子が終わることはない（終わった後に届いた init が activation を作り直さない）。
  type HostedStatus = Working | Disposing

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
    // 上の層が解放処理を終えた。panic のときは、解放処理を待たない。
    disposeCommitted: bool,
    // 親が dispose を送ってきた。または、親がもうこの activation を知らない。
    released: bool,
  }

  /// 引数に渡した grant の出どころ。
  type Source = Own(Resource) | Borrowed(GrantUri)

  /// 子に渡す引数の一つ。同じ activation に同じ出どころの引数を渡す間は、同じものを使い続ける。
  type Argument = {
    // エンドポイントの中で一意な名前。derive の label にも使う。
    label: int,
    source: Source,
    // 子を holder として用意した grant。derive の応答を待つ間は None である。
    grant: Option[GrantUri],
    // この引数を含めて送った revision のうち最も新しいもの。まだ送っていなければ -1。
    lastRevision: int,
  }

  /// 親として起動した activation。
  type Started = {
    child: Did,
    component: GrantUri,
    spawnedBy: Set[ActivationKey],
    // init に受理の応答を受け取った。それまでは revise・dispose を送らない。
    initialized: bool,
    // 上の層が今、子に持たせたい引数（label の集合）。
    wanted: Set[int],
    // wanted を、まだ子に送っていない。
    unsent: bool,
    // 最後に送った revision。init が 0 で、init をまだ送っていなければ -1。
    sentRevision: int,
    acknowledgedRevision: int,
    // wanted の引数と、子がまだ手放していない引数。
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
    // 完了するまで送り続ける（activation/*、grant/derive、寿命の規則による grant/revoke）。どれも冪等である。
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

  pure def grantsOf(arguments: Set[Argument]): Set[GrantUri] =
    arguments.map(argument => match argument.grant {
      | Some(grant) => Set(grant)
      | None => Set()
    }).flatten()

  /// 引数の grant を閉じる。自分が発行したものは失効させ、derive させたものは issuer に revoke を送る。
  /// derive の応答をまだ受け取っていない引数は、応答が届いたときに閉じる（deriveAnswered）。
  pure def close(endpoint: Endpoint, arguments: Set[Argument]): Endpoint =
    arguments.fold(endpoint, (current, argument) =>
      match argument.grant {
        | None => current
        | Some(grant) =>
            match argument.source {
              | Own(_) => { ...current, issuer: revokeLocally(current.issuer, grant.grant) }
              | Borrowed(_) => current.enqueue(grant.resource.issuer, Revoke(grant), None, true)
            }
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

  /// 起動する側が子に渡してよい grant。木の根（spawnedBy が空）では root grant、
  /// そうでなければ、起動する側の activation が使える grant である。自分のリソースは、いつでも渡してよい。
  pure def offered(endpoint: Endpoint, spawnedBy: Set[ActivationKey]): Set[GrantUri] =
    if (spawnedBy == Set()) endpoint.rootGrants
    else spawnedBy.map(key => usable(endpoint.hosted.get(key))).flatten()

  // ---- 親の側 ----

  /// 行を消し、引数の grant を閉じる。その activation に宛てて送り続けていたものは、送るのをやめる。
  pure def remove(endpoint: Endpoint, activation: int): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else {
      pure val row = endpoint.started.get(activation)
      pure val stopped = endpoint.outbox.keys().mapBy(id => {
        pure val entry = endpoint.outbox.get(id)
        pure val concerns = entry.receiver == row.child and (match entry.message {
          | Init(init) => init.activation == activation
          | Revise(change) => change.activation == activation
          | Dispose(target) => target == activation
          | _ => false
        })
        if (concerns and entry.delivery == Pending) { ...entry, delivery: Abandoned } else entry
      })
      close({ ...endpoint, started: endpoint.started.without(activation), outbox: stopped }, row.arguments)
    }

  /// 子が手放した引数を閉じる。今は渡したくなく、子が反映済みの revision より前にしか送っていないものである。
  /// 一度も送っていない引数は、渡したくなくなった時点で閉じる。
  pure def prune(endpoint: Endpoint, activation: int): Endpoint = {
    pure val row = endpoint.started.get(activation)
    pure val released = row.arguments.filter(argument =>
      not(row.wanted.contains(argument.label)) and argument.lastRevision < row.acknowledgedRevision)
    close({
      ...endpoint,
      started: endpoint.started.set(activation, { ...row, arguments: row.arguments.exclude(released) }),
    }, released)
  }

  /// 送れるものを送る。
  ///   - init は、渡したい引数の grant がそろったら送る。
  ///   - revise・dispose は、init に受理の応答を受け取ってから送る。
  ///   - revise は、渡したい引数の grant がそろったら、最新のものだけを送る。
  ///   - init を送る前に dispose を求められたら、子には何も送らずに終える。
  pure def flush(endpoint: Endpoint, activation: int): Endpoint = {
    pure val row = endpoint.started.get(activation)
    pure val chosen = row.arguments.filter(argument => row.wanted.contains(argument.label))
    pure val ready = chosen.forall(argument => argument.grant != None)
    pure val others = row.arguments.exclude(chosen)
    if (row.sentRevision < 0)
      if (row.disposeRequested) remove(endpoint, activation)
      else if (not(ready)) endpoint
      else {
        ...endpoint,
        started: endpoint.started.set(activation, {
          ...row,
          sentRevision: 0,
          unsent: false,
          arguments: others.union(chosen.map(argument => { ...argument, lastRevision: 0 })),
        }),
      }.enqueue(row.child, Init({ component: row.component, activation: activation, arguments: grantsOf(chosen) }), None, true)
    else if (not(row.initialized)) endpoint
    else if (row.disposeRequested)
      if (row.disposeSent) endpoint
      else { ...endpoint, started: endpoint.started.set(activation, { ...row, disposeSent: true }) }
        .enqueue(row.child, Dispose(activation), None, true)
    else if (row.unsent and ready) {
      ...endpoint,
      started: endpoint.started.set(activation, {
        ...row,
        sentRevision: row.sentRevision + 1,
        unsent: false,
        arguments: others.union(chosen.map(argument => { ...argument, lastRevision: row.sentRevision + 1 })),
      }),
    }.enqueue(row.child, Revise({ activation: activation, revision: row.sentRevision + 1, arguments: grantsOf(chosen) }), None, true)
    else endpoint
  }

  /// 子に持たせたい引数を決める。出どころごとに、子を holder とする grant を用意する。
  ///   - すでに同じ出どころの引数があれば、それを使う。
  ///   - 自分のリソースなら、その場で grant を作る。
  ///   - 他人のリソースなら、issuer に grant/derive を送り、応答を待つ。
  pure def setArguments(endpoint: Endpoint, activation: int, sources: Set[Source]): Endpoint = {
    pure val row = endpoint.started.get(activation)
    pure val prepared = sources.fold({ endpoint: endpoint, wanted: Set(), added: Set() }, (state, source) => {
      pure val existing = row.arguments.filter(argument => argument.source == source)
      if (existing != Set()) { ...state, wanted: state.wanted.union(existing.map(argument => argument.label)) }
      else {
        pure val label = state.endpoint.next
        pure val labelled = { ...state.endpoint, next: label + 1 }
        match source {
          | Own(target) => {
              pure val issued = issue(labelled.issuer, target, row.child)
              {
                endpoint: { ...labelled, issuer: issued.issuer },
                wanted: state.wanted.union(Set(label)),
                added: state.added.union(Set({ label: label, source: source, grant: Some(issued.uri), lastRevision: -1 })),
              }
            }
          | Borrowed(grant) => {
              endpoint: labelled.enqueue(grant.resource.issuer, Derive({ grant: grant, holder: row.child, label: label }), None, true),
              wanted: state.wanted.union(Set(label)),
              added: state.added.union(Set({ label: label, source: source, grant: None, lastRevision: -1 })),
            }
        }
      }
    })
    pure val updated = {
      ...prepared.endpoint,
      started: prepared.endpoint.started.set(activation, {
        ...row,
        wanted: prepared.wanted,
        unsent: true,
        arguments: row.arguments.union(prepared.added),
      }),
    }
    flush(prune(updated, activation), activation)
  }

  /// 子の activation を起動する。component と sources は、offered の範囲になければならない。
  pure def start(endpoint: Endpoint, spawnedBy: Set[ActivationKey], component: GrantUri, sources: Set[Source]): Endpoint = {
    pure val activation = endpoint.next
    setArguments({
      ...endpoint,
      next: activation + 1,
      started: endpoint.started.put(activation, {
        child: component.resource.issuer,
        component: component,
        spawnedBy: spawnedBy,
        initialized: false,
        wanted: Set(),
        unsent: true,
        sentRevision: -1,
        acknowledgedRevision: 0,
        arguments: Set(),
        disposeRequested: false,
        disposeSent: false,
        panicked: false,
      }),
    }, activation, sources)
  }

  /// 子の引数を差し替える。子に届くのは、送る時点で最新のものだけである。
  pure def revise(endpoint: Endpoint, activation: int, sources: Set[Source]): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else if (endpoint.started.get(activation).disposeRequested) endpoint
    else setArguments(endpoint, activation, sources)

  pure def dispose(endpoint: Endpoint, activation: int): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else flush({
      ...endpoint,
      started: endpoint.started.setBy(activation, row => { ...row, disposeRequested: true }),
    }, activation)

  /// 強制終了。子の応答を待たずに行を消し、引数の grant を閉じる。
  pure def terminate(endpoint: Endpoint, activation: int): Endpoint = remove(endpoint, activation)

  // ---- 子の側：上の層が呼ぶ操作 ----

  /// activation の失敗。計算を止め、子孫に dispose を送り、親に知らせる。上の層の解放処理は待たない。
  /// 引数の grant は、終了を報告するまで保持する（使わない）。
  pure def panic(endpoint: Endpoint, key: ActivationKey): Endpoint =
    if (not(endpoint.hosted.has(key))) endpoint
    else if (not(mayAct(endpoint.hosted.get(key)))) endpoint
    else {
      pure val stopping = {
        ...endpoint,
        hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, status: Disposing, disposeCommitted: true }),
      }
      pure val cancelled = spawnedFrom(stopping, key).fold(stopping, (current, activation) => dispose(current, activation))
      cancelled.enqueue(key.parent, Report({ activation: key.activation, event: Panicked }), None, true)
    }

  /// 手放す grant を、自分が起動した activation がまだ持っている（条件 I3 の違反）。
  /// derive の応答を待っている引数も、持っているものとして数える。
  pure def stillLent(endpoint: Endpoint, key: ActivationKey, leaving: Set[GrantUri]): bool =
    spawnedFrom(endpoint, key).exists(activation => {
      pure val row = endpoint.started.get(activation)
      leaving.contains(row.component) or row.arguments.exists(argument =>
        match argument.source {
          | Borrowed(grant) => leaving.contains(grant)
          | Own(_) => false
        })
    })

  /// 上の層が、最新の revision の反映を終えたと宣言できる。手放す grant を使う送信が、すべて終わっている。
  pure def mayCommitRevision(endpoint: Endpoint, key: ActivationKey): bool = {
    pure val hosted = endpoint.hosted.get(key)
    and {
      hosted.status == Working,
      hosted.latestRevision > hosted.appliedRevision,
      pendingUses(endpoint, key).intersect(closing(hosted)) == Set(),
    }
  }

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

  /// activation を終えられる。親が dispose を送ってきていて、子孫がすべて終わり、代わりに送った種別のメソッドの
  /// 送信もすべて終わっている。
  pure def mayFinishDispose(endpoint: Endpoint, key: ActivationKey): bool = and {
    endpoint.hosted.get(key).status == Disposing,
    endpoint.hosted.get(key).disposeCommitted,
    endpoint.hosted.get(key).released,
    spawnedFrom(endpoint, key) == Set(),
    pendingUses(endpoint, key) == Set(),
  }

  /// activation を終えて、親に報告する。
  pure def finishDispose(endpoint: Endpoint, key: ActivationKey): Endpoint =
    { ...endpoint, hosted: endpoint.hosted.without(key) }
      .enqueue(key.parent, Report({ activation: key.activation, event: Disposed }), None, true)

  // ---- 届いたリクエストの処理 ----

  type Handled = { endpoint: Endpoint, answer: Answer }

  /// 同じ (親, activation) の init は、二度目以降は何もせず受理する。この判定は、component の grant の
  /// 検証より先に行う（grant が失効した後の再送に 1103 を返すと、親は起動していないと誤解する）。
  pure def handleInit(endpoint: Endpoint, sender: Did, component: GrantUri, activation: int, arguments: Set[GrantUri], accepts: bool): Handled = {
    pure val key = { parent: sender, activation: activation }
    if (endpoint.hosted.has(key)) { endpoint: endpoint, answer: Done }
    else match check(endpoint.issuer, component, sender) {
      | Denied(code) => { endpoint: endpoint, answer: Declined(code) }
      | Passed(target) =>
          if (target.kind != "component") { endpoint: endpoint, answer: Declined(NO_METHOD) }
          // component は、受け付けない引数を、永続化する前に拒否する。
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
                released: false,
              }),
            },
            answer: Done,
          }
    }
  }

  /// 子は、受け取った revise のうち最大の revision だけを持つ。古いものと、停止中に届いたものは、受理して捨てる。
  pure def handleRevise(endpoint: Endpoint, sender: Did, activation: int, revision: int, arguments: Set[GrantUri], accepts: bool): Handled = {
    pure val key = { parent: sender, activation: activation }
    match endpoint.hosted.lookup(key) {
      | None => { endpoint: endpoint, answer: Declined(UNKNOWN_ACTIVATION) }
      | Some(hosted) =>
          match hosted.status {
            | Disposing => { endpoint: endpoint, answer: Done }
            | Working =>
                if (revision <= hosted.latestRevision) { endpoint: endpoint, answer: Done }
                else if (not(accepts)) { endpoint: endpoint, answer: Declined(INVALID_PARAMS) }
                else {
                  endpoint: {
                    ...endpoint,
                    hosted: endpoint.hosted.set(key, {
                      ...hosted,
                      latestRevision: revision,
                      latestArguments: arguments,
                      heldArguments: hosted.heldArguments.union(arguments),
                    }),
                  },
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
          endpoint: { ...endpoint, hosted: endpoint.hosted.set(key, { ...hosted, status: Disposing, released: true }) },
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
                  endpoint: prune({
                    ...endpoint,
                    started: endpoint.started.set(activation, {
                      ...row,
                      acknowledgedRevision: maximum(row.acknowledgedRevision, revision),
                    }),
                  }, activation),
                  answer: Done,
                }
            // 子が失敗した。上の層に知らせ、子が終われるように dispose を送る。
            | Panicked => {
                endpoint: dispose({ ...endpoint, started: endpoint.started.set(activation, { ...row, panicked: true }) }, activation),
                answer: Done,
              }
            | Disposed => { endpoint: remove(endpoint, activation), answer: Done }
          }
    }

  pure def handleDerive(endpoint: Endpoint, sender: Did, grant: GrantUri, holder: Did, label: int, remembersLabels: bool): Handled = {
    pure val derived = derive(endpoint.issuer, sender, [{ grant: grant, holder: holder, label: label }], remembersLabels)
    match derived.derivation {
      | DeriveDenied(code) => { endpoint: endpoint, answer: Declined(code) }
      | Derived(uris) => { endpoint: { ...endpoint, issuer: derived.issuer }, answer: Granted(uris[0]) }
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

  pure def handle(endpoint: Endpoint, sender: Did, message: Message, accepts: bool, remembersLabels: bool): Handled =
    match message {
      | Init(init) => handleInit(endpoint, sender, init.component, init.activation, init.arguments, accepts)
      | Revise(change) => handleRevise(endpoint, sender, change.activation, change.revision, change.arguments, accepts)
      | Dispose(activation) => handleDispose(endpoint, sender, activation)
      | Report(report) => handleReport(endpoint, sender, report.activation, report.event)
      | Derive(request) => handleDerive(endpoint, sender, request.grant, request.holder, request.label, remembersLabels)
      | Revoke(grant) => handleRevoke(endpoint, sender, grant)
      | Use(grant) => handleUse(endpoint, sender, grant)
    }

  // ---- 届いた応答の処理 ----

  pure def initAnswered(endpoint: Endpoint, activation: int, answer: Answer): Endpoint =
    if (not(endpoint.started.has(activation))) endpoint
    else match answer {
      | Declined(_) => remove(endpoint, activation)
      | _ => flush({ ...endpoint, started: endpoint.started.setBy(activation, row => { ...row, initialized: true }) }, activation)
    }

  /// 子が revise を拒否したら、親は望む状態を子に持たせられない。その子を dispose する。
  /// 1201 は、子がすでに終わっていることを表すので、何もしない。
  pure def reviseAnswered(endpoint: Endpoint, activation: int, answer: Answer): Endpoint =
    match answer {
      | Declined(code) => if (code == UNKNOWN_ACTIVATION) endpoint else dispose(endpoint, activation)
      | _ => endpoint
    }

  /// 報告に 1201 が返ったら、親はもうこの activation を知らない。自分で終わらせる。
  pure def reportAnswered(endpoint: Endpoint, key: ActivationKey, answer: Answer): Endpoint =
    if (answer == Declined(UNKNOWN_ACTIVATION) and endpoint.hosted.has(key))
      { ...endpoint, hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, status: Disposing, released: true }) }
    else endpoint

  /// derive の応答。
  ///   - grant が得られ、それを待っている引数があれば、引数に入れて、送れるものを送る。
  ///   - grant が得られたが、待っている引数がもうなければ（差し替えや停止で不要になった）、すぐに revoke を送る。
  ///   - 拒否されたら、元の grant はもう使えない。その引数を待っている子を dispose し、起動した側の activation を
  ///     panic させる（失効した grant を使おうとしたのと同じ扱い）。
  pure def deriveAnswered(endpoint: Endpoint, label: int, answer: Answer): Endpoint = {
    pure val waiting = endpoint.started.keys().filter(activation =>
      endpoint.started.get(activation).arguments.exists(argument => argument.label == label))
    match answer {
      | Granted(grant) =>
          if (waiting == Set()) endpoint.enqueue(grant.resource.issuer, Revoke(grant), None, true)
          else waiting.fold(endpoint, (current, activation) =>
            flush({
              ...current,
              started: current.started.setBy(activation, row => {
                ...row,
                arguments: row.arguments.map(argument =>
                  if (argument.label == label) { ...argument, grant: Some(grant) } else argument),
              }),
            }, activation))
      | Declined(_) =>
          waiting.fold(endpoint, (current, activation) =>
            if (not(current.started.has(activation))) current
            else dispose(
              current.started.get(activation).spawnedBy.fold(current, (inner, key) => panic(inner, key)),
              activation))
      | Done => endpoint
    }
  }

  /// activation の代わりに送った種別のメソッドが拒否されたら、その activation は panic を起こす。
  pure def useAnswered(endpoint: Endpoint, owner: Option[ActivationKey], answer: Answer): Endpoint =
    match answer {
      | Declined(_) =>
          match owner {
            | Some(key) => panic(endpoint, key)
            | None => endpoint
          }
      | _ => endpoint
    }

  /// 再送の期限を過ぎた送信を諦める。送り続けるものは諦めない。拒否されたときと同じく、activation は panic を起こす。
  pure def abandon(endpoint: Endpoint, id: int): Endpoint = {
    pure val entry = endpoint.outbox.get(id)
    if (entry.persistent or entry.delivery != Pending) endpoint
    else useAnswered(
      { ...endpoint, outbox: endpoint.outbox.set(id, { ...entry, delivery: Abandoned }) },
      entry.owner,
      Declined(INVALID_PARAMS))
  }

  pure def receiveAnswer(endpoint: Endpoint, id: int, answer: Answer): Endpoint =
    match endpoint.outbox.lookup(id) {
      | None => endpoint
      | Some(entry) =>
          if (entry.delivery != Pending) endpoint
          else {
            pure val recorded = { ...endpoint, outbox: endpoint.outbox.set(id, { ...entry, delivery: Answered(answer) }) }
            match entry.message {
              | Init(init) => initAnswered(recorded, init.activation, answer)
              | Revise(change) => reviseAnswered(recorded, change.activation, answer)
              | Report(report) => reportAnswered(recorded, { parent: entry.receiver, activation: report.activation }, answer)
              | Derive(request) => deriveAnswered(recorded, request.label, answer)
              | Use(_) => useAnswered(recorded, entry.owner, answer)
              | _ => recorded
            }
          }
    }
}
