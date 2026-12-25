// -*- mode: Bluespec; -*-
/// Component 層。instance の起動・引数の差し替え・停止と、引数として渡した grant の寿命。
///
/// 一つのエンドポイントの状態と、その上の操作を定める。操作は三種類ある。
///   - 上の層が呼ぶもの（start、revise、dispose、terminate、commitRevision、commitDispose、panic）
///   - 届いたリクエストの処理（handle）
///   - 届いた応答の処理（receiveAnswer）
///
/// component は、起動できる定義を表す種別である。メソッドを持たず、その grant が「起動してよい」という
/// 権限になる。instance は component の起動一回分で、所有者（親のエンドポイント）は一つである。
///
/// このモデルが省いているもの：
///   - 型引数と引数の値の構造。引数は grant の集合として扱う。
///   - 自分の component を、grant を介さずに起動すること。
module component {
  import common.* from "./common"
  import auth.* from "./auth"
  import lifetime.* from "./lifetime"
  import resource.* from "./resource"

  pure val UNKNOWN_INSTANCE = 1201

  /// 子から見た instance の名前。親が違えば、同じ番号でも別の instance である。
  type InstanceKey = { parent: Did, instanceId: int }

  pure val INSTANCE_ID_REUSED = 1202
  /// reason は種類の URI、diagnostics は残りの Data 全体を表す不透明な値。再送の指示を持たない。
  type Problem = { reason: str, diagnostics: str }
  pure def problem(uri: str): Problem = { reason: uri, diagnostics: "" }
  /// 操作の拒否と子の終了は別に観測する。未送信の更新にはまだ rev がない。
  type Operation = Startup | PreparingUpdate | Update(int)
  type Rejection = { instanceId: int, operation: Operation, code: int }
  type Outcome = Completed | Crashed(Problem) | NeverStarted | Indeterminate
  type Event = Revised(int) | Disposed(Outcome) | Panicked(Problem)

  type Message =
    | Init({ component: GrantUri, instanceId: int, arguments: Set[GrantUri] })
    | Revise({ instanceId: int, revision: int, arguments: Set[GrantUri] })
    | Dispose(int)
    | Report({ instanceId: int, event: Event })
    | Derive(DeriveRequest)
    | Revoke(GrantUri)
    // 種別のメソッド（sink/emit など）。
    | Use(GrantUri)

  type Answer = Done | Declined(int)

  /// 終了処理中も行を保持する。終了時に再作成を禁止し、最終報告を永続化する。
  type HostedStatus = Working | Disposing

  type Hosted = {
    component: GrantUri,
    failure: Option[Problem],
    appliedRevision: int,
    // 最新版の反映宣言後、外す引数への送信が終わるのを待っている。
    waitingForUses: bool,
    // 受け取ったうち最も新しい revision。applied と違う間は、上の層の反映を待っている。
    latestRevision: int,
    latestArguments: Set[GrantUri],
    // 反映済みの revision と、その後に受け取ったすべての revision の引数。
    // 飛ばした revision の引数も、次の反映を報告するまでは使えるので、ここに残る。
    heldArguments: Set[GrantUri],
    status: HostedStatus,
    // 上の層が解放処理を終えた。panic のときは、解放処理を待たない。
    disposeCommitted: bool,
    // 親が dispose を送ってきた。または、親がもうこの instance を知らない。
    released: bool,
  }

  /// 引数に渡した grant の出どころ。
  type Source = Own(Resource) | Borrowed(GrantUri)

  /// 子に渡す引数の一つ。同じ instance に同じ出どころの引数を渡す間は、同じものを使い続ける。
  type Argument = {
    source: Source,
    // URI は親が先に決める。提供者が登録を確認するまでは子に渡さない。
    grant: GrantUri,
    registered: bool,
    // この引数を含めて送った revision のうち最も新しいもの。まだ送っていなければ -1。
    lastRevision: int,
  }

  /// 親として起動した instance。
  type Started = {
    child: Did,
    component: GrantUri,
    spawnedBy: Set[InstanceKey],
    // init の受理まで revise を待つ。dispose は先行できる。
    initialized: bool,
    // 上の層が今、子に持たせたい引数（grantId の集合）。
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

  /// sink/emit は最初の RPC 送信を確定するまで Preparing に置ける（§1.7）。
  /// Pending にしたら、再転送中も Preparing に戻さない。先に送った写しが届きうる。
  type Delivery = Preparing | Cancelled | Pending | Answered(Answer) | Abandoned

  pure def outstanding(delivery: Delivery): bool = delivery == Preparing or delivery == Pending

  type Outgoing = {
    receiver: Did,
    message: Message,
    // どの instance の代わりに送ったか。
    owner: Option[InstanceKey],
    // 完了するまで送り続ける（persists）。
    persistent: bool,
    delivery: Delivery,
  }

  type Endpoint = {
    self: Did,
    issuer: Issuer,
    rootGrants: Set[GrantUri],
    hosted: InstanceKey -> Hosted,
    closedInstances: Set[InstanceKey],
    // 検査用の最後の観測。遷移の判断には使わない。
    lastRejection: Option[Rejection],
    lastEnd: Option[{ instanceId: int, outcome: Outcome }],
    started: int -> Started,
    outbox: int -> Outgoing,
    next: int,
  }

  // ---- 共通の部品 ----

  /// 受信・回収の前に同じ時計の下限を適用する。送信中の終了報告は削除しない。
  pure def collect(endpoint: Endpoint, now: int): Endpoint = {
    pure val issuer = collectGrants(endpoint.issuer, now)
    {
      ...endpoint, issuer: issuer,
      closedInstances: endpoint.closedInstances.filter(key => not(expired(issuer.clock, key.instanceId))),
    }
  }

  /// 完了するまで送り続けるメッセージ。相手の進行か、寿命の後始末がそれに頼るものである。
  ///
  /// RPC 層は、期限でやめるリクエストを高々一度だけ処理し、送信者が結果を受け取ったリクエストを処理し直さない。
  /// 残るのは、送り続けるリクエストが、送信者がまだ待っている間に処理し直されることだけである
  /// （受信者が、保持期間のあいだ一度も写しを受け取らずに記録を忘れたとき）。
  /// 作成要求は登録の照合を続け、取り消すときだけ終了要求に切り替える。
  ///   Init    有効な行を照合し、閉じたキーと期限外の新規作成を拒否する。
  ///   Revise  revision が単調に増える。最大のものだけを反映する。
  ///   Dispose Disposing への遷移は一度だけ起きる。
  ///   Report  Revised は単調、Panicked は終了を要求し、Disposed の二度目は行がなく 1201 になる。
  ///   Derive  同じ (grantor, grantId) の登録を繰り返しても grant は増えない。
  ///   Revoke  失効は一度だけ起きる。
  /// Use（種別のメソッド）は、処理し直されてよいとは限らないので、期限でやめる。
  pure def persists(message: Message): bool =
    match message {
      | Init(_) => true
      | Revise(_) => true
      | Dispose(_) => true
      | Report(_) => true
      | Derive(_) => true
      | Revoke(_) => true
      | Use(_) => false
    }

  pure def enqueue(endpoint: Endpoint, receiver: Did, message: Message, owner: Option[InstanceKey]): Endpoint = {
    ...endpoint,
    outbox: endpoint.outbox.put(endpoint.next, { receiver: receiver, message: message, owner: owner, persistent: persists(message), delivery: Pending }),
    next: endpoint.next + 1,
  }

  /// 取り消せるのは、まだ一度も RPC として送っていないイベントだけである。
  pure def prepareEmit(endpoint: Endpoint, key: InstanceKey, sink: GrantUri): Endpoint = {
    pure val queued = endpoint.enqueue(sink.resource.issuer, Use(sink), Some(key))
    { ...queued, outbox: queued.outbox.setBy(endpoint.next, entry => { ...entry, delivery: Preparing }) }
  }

  /// 中断と最初の送信は同じ行を取り合う。Pending を永続化してから確定用の POST を送る。
  pure def finishPreparation(endpoint: Endpoint, id: int, cancel: bool): Endpoint =
    if (endpoint.outbox.get(id).delivery != Preparing) endpoint
    else {
      pure val updated = { ...endpoint, outbox: endpoint.outbox.setBy(id, entry =>
        { ...entry, delivery: if (cancel) Cancelled else Pending }) }
      if (cancel) resumeRevision(updated, endpoint.outbox.get(id).owner) else updated
    }

  pure def grantsOf(arguments: Set[Argument]): Set[GrantUri] =
    arguments.filter(argument => argument.registered).map(argument => argument.grant)

  /// 作成の再送停止と、必要な終了要求の登録は一緒に確定する。
  pure def stopCreation(endpoint: Endpoint, matches: Message => bool): Endpoint = {
    ...endpoint,
    outbox: endpoint.outbox.keys().mapBy(id => {
      pure val entry = endpoint.outbox.get(id)
      if (entry.delivery == Pending and matches(entry.message)) { ...entry, delivery: Abandoned } else entry
    }),
  }

  pure def close(endpoint: Endpoint, arguments: Set[Argument]): Endpoint =
    arguments.fold(endpoint, (current, argument) =>
      match argument.source {
        | Own(_) => { ...current, issuer: revokeLocally(current.issuer, argument.grant.key) }
        | Borrowed(_) => {
            pure val stopped = stopCreation(current, message => match message {
              | Derive(request) => derivedUri(current.self, request) == argument.grant
              | _ => false
            })
            // 拒否された作成に対して他の登録を取り消してはならない。
            if (argument.registered or stopped != current)
              stopped.enqueue(argument.grant.resource.issuer, Revoke(argument.grant), None)
            else current
          }
      })

  pure def spawnedFrom(endpoint: Endpoint, key: InstanceKey): Set[int] =
    endpoint.started.keys().filter(instanceId => endpoint.started.get(instanceId).spawnedBy.contains(key))

  /// instance が使ってよい grant。反映を終えるまでは、それまでに受け取った引数をすべて使ってよい。
  pure def usable(hosted: Hosted): Set[GrantUri] = hosted.heldArguments

  /// 最新の revision を反映したときに手放す grant。
  pure def closing(hosted: Hosted): Set[GrantUri] = hosted.heldArguments.exclude(hosted.latestArguments)

  /// instance が、新しい送信や起動を行える状態である。
  pure def mayAct(hosted: Hosted): bool =
    match hosted.status {
      | Working => true
      | Disposing => not(hosted.disposeCommitted)
    }

  /// instance の代わりに送り、まだ応答のない種別のメソッドが使っている grant。
  pure def pendingUses(endpoint: Endpoint, key: InstanceKey): Set[GrantUri] =
    endpoint.outbox.keys().map(id => {
      pure val entry = endpoint.outbox.get(id)
      if (entry.owner == Some(key) and outstanding(entry.delivery))
        match entry.message {
          | Use(grant) => Set(grant)
          | _ => Set()
        }
      else Set()
    }).flatten()

  /// 起動する側が子に渡してよい grant。木の根（spawnedBy が空）では root grant、
  /// そうでなければ、起動する側の instance が使える grant である。自分のリソースは、いつでも渡してよい。
  pure def offered(endpoint: Endpoint, spawnedBy: Set[InstanceKey]): Set[GrantUri] =
    if (spawnedBy == Set()) endpoint.rootGrants
    else spawnedBy.map(key => usable(endpoint.hosted.get(key))).flatten()

  // ---- 親の側 ----

  /// 行を消し、引数の grant を閉じる。その instance に宛てて送り続けていたものは、送るのをやめる。
  pure def remove(endpoint: Endpoint, instanceId: int): Endpoint =
    if (not(endpoint.started.has(instanceId))) endpoint
    else {
      pure val row = endpoint.started.get(instanceId)
      pure val stopped = endpoint.outbox.keys().mapBy(id => {
        pure val entry = endpoint.outbox.get(id)
        pure val concerns = entry.receiver == row.child and (match entry.message {
          | Init(init) => init.instanceId == instanceId
          | Revise(change) => change.instanceId == instanceId
          | Dispose(target) => target == instanceId
          | _ => false
        })
        if (concerns and entry.delivery == Pending) { ...entry, delivery: Abandoned } else entry
      })
      close({ ...endpoint, started: endpoint.started.without(instanceId), outbox: stopped }, row.arguments)
    }

  /// 子が手放した引数を閉じる。今は渡したくなく、子が反映済みの revision より前にしか送っていないものである。
  /// 一度も送っていない引数は、渡したくなくなった時点で閉じる。
  pure def prune(endpoint: Endpoint, instanceId: int): Endpoint = {
    pure val row = endpoint.started.get(instanceId)
    pure val released = row.arguments.filter(argument =>
      not(row.wanted.contains(argument.grant.key.grantId)) and argument.lastRevision < row.acknowledgedRevision)
    close({
      ...endpoint,
      started: endpoint.started.set(instanceId, { ...row, arguments: row.arguments.exclude(released) }),
    }, released)
  }

  /// 送れるものを送る。
  ///   - init は、渡したい引数の grant がそろったら送る。
  ///   - dispose は作成の応答を待たずに送る。revise は受理を待つ。
  ///   - revise は、渡したい引数の grant がそろったら、最新のものだけを送る。
  ///   - init を送る前に dispose を求められたら、子には何も送らずに終える。
  pure def flush(endpoint: Endpoint, instanceId: int): Endpoint = {
    pure val row = endpoint.started.get(instanceId)
    pure val chosen = row.arguments.filter(argument => row.wanted.contains(argument.grant.key.grantId))
    pure val ready = chosen.forall(argument => argument.registered)
    pure val others = row.arguments.exclude(chosen)
    if (row.sentRevision < 0)
      if (row.disposeRequested) remove(endpoint, instanceId)
      else if (not(ready)) endpoint
      else {
        ...endpoint,
        started: endpoint.started.set(instanceId, {
          ...row,
          sentRevision: 0,
          unsent: false,
          arguments: others.union(chosen.map(argument => { ...argument, lastRevision: 0 })),
        }),
      }.enqueue(row.child, Init({ component: row.component, instanceId: instanceId, arguments: grantsOf(chosen) }), None)
    else if (row.disposeRequested)
      if (row.disposeSent) endpoint
      else {
        pure val stopped = stopCreation(endpoint, message => match message {
          | Init(request) => request.instanceId == instanceId
          | _ => false
        })
        { ...stopped, started: stopped.started.set(instanceId, { ...row, disposeSent: true }) }
          .enqueue(row.child, Dispose(instanceId), None)
      }
    else if (not(row.initialized)) endpoint
    else if (row.unsent and ready) {
      ...endpoint,
      started: endpoint.started.set(instanceId, {
        ...row,
        sentRevision: row.sentRevision + 1,
        unsent: false,
        arguments: others.union(chosen.map(argument => { ...argument, lastRevision: row.sentRevision + 1 })),
      }),
    }.enqueue(row.child, Revise({ instanceId: instanceId, revision: row.sentRevision + 1, arguments: grantsOf(chosen) }), None)
    else endpoint
  }

  /// 子に持たせたい引数を決める。出どころごとに、子を holder とする grant を用意する。
  ///   - すでに同じ出どころの引数があれば、それを使う。
  ///   - 自分のリソースなら、その場で grant を作る。
  ///   - 他人のリソースなら、issuer に grant/derive を送り、応答を待つ。
  pure def setArguments(endpoint: Endpoint, instanceId: int, sources: Set[Source]): Endpoint = {
    pure val row = endpoint.started.get(instanceId)
    pure val prepared = sources.fold({ endpoint: endpoint, wanted: Set(), added: Set() }, (state, source) => {
      pure val existing = row.arguments.filter(argument => argument.source == source)
      if (existing != Set()) { ...state, wanted: state.wanted.union(existing.map(argument => argument.grant.key.grantId)) }
      else {
        pure val current = state.endpoint
        pure val preparedGrant = match source {
          | Own(target) => {
              pure val issued = issue(current.issuer, target, row.child)
              { endpoint: { ...current, issuer: issued.issuer }, grant: issued.uri, registered: true }
            }
          | Borrowed(grant) => {
              pure val reserved = reserveGrant(current.issuer, grant.resource)
              pure val request = Derive({ grant: grant, holder: row.child, grantId: reserved.uri.key.grantId })
              {
                endpoint: enqueue({ ...current, issuer: reserved.issuer }, grant.resource.issuer, request, None),
                grant: reserved.uri,
                registered: false,
              }
            }
        }
        {
          endpoint: preparedGrant.endpoint,
          wanted: state.wanted.union(Set(preparedGrant.grant.key.grantId)),
          added: state.added.union(Set({
            source: source, grant: preparedGrant.grant, registered: preparedGrant.registered, lastRevision: -1,
          })),
        }
      }
    })
    pure val updated = {
      ...prepared.endpoint,
      started: prepared.endpoint.started.set(instanceId, {
        ...row,
        wanted: prepared.wanted,
        unsent: true,
        arguments: row.arguments.union(prepared.added),
      }),
    }
    flush(prune(updated, instanceId), instanceId)
  }

  /// 子の instance を起動する。component と sources は、offered の範囲になければならない。
  pure def start(endpoint: Endpoint, spawnedBy: Set[InstanceKey], component: GrantUri, sources: Set[Source]): Endpoint = {
    pure val instanceId = freshId(endpoint.issuer.clock, endpoint.next)
    setArguments({
      ...endpoint,
      next: endpoint.next + 1,
      started: endpoint.started.put(instanceId, {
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
    }, instanceId, sources)
  }

  /// 子の引数を差し替える。子に届くのは、送る時点で最新のものだけである。
  pure def revise(endpoint: Endpoint, instanceId: int, sources: Set[Source]): Endpoint =
    if (not(endpoint.started.has(instanceId))) endpoint
    else if (endpoint.started.get(instanceId).disposeRequested) endpoint
    else setArguments(endpoint, instanceId, sources)

  pure def dispose(endpoint: Endpoint, instanceId: int): Endpoint =
    if (not(endpoint.started.has(instanceId))) endpoint
    else {
      // 以降は新しい引数を送らない。未送信分はここで回収し、子に渡した分は L3・L4 に従う。
      pure val stopping = {
        ...endpoint,
        started: endpoint.started.setBy(instanceId, row =>
          { ...row, disposeRequested: true, wanted: Set(), unsent: false }),
      }
      flush(prune(stopping, instanceId), instanceId)
    }

  /// 強制終了。子の応答を待たずに行を消し、引数の grant を閉じる。
  pure def terminate(endpoint: Endpoint, instanceId: int): Endpoint =
    if (not(endpoint.started.has(instanceId))) endpoint
    else {
      pure val row = endpoint.started.get(instanceId)
      pure val removed = remove(endpoint, instanceId)
      // 親が待たなくなっても子に停止の意思を届ける。
      if (row.sentRevision < 0) removed else removed.enqueue(row.child, Dispose(instanceId), None)
    }

  // ---- 子の側：上の層が呼ぶ操作 ----

  /// instance の失敗。計算を止め、子孫に dispose を送り、親に知らせる。上の層の解放処理は待たない。
  /// 引数の grant は、終了を報告するまで保持する（使わない）。
  pure def panicWith(endpoint: Endpoint, key: InstanceKey, error: Problem): Endpoint =
    if (not(endpoint.hosted.has(key))) endpoint
    // commitDispose の後にも確定済みの送信が失敗しうる。最初の理由だけを残す。
    else if (endpoint.hosted.get(key).failure != None) endpoint
    else {
      pure val stopping = {
        ...endpoint,
        hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, status: Disposing, disposeCommitted: true, failure: Some(error) }),
      }
      pure val cancelled = spawnedFrom(stopping, key).fold(stopping, (current, instanceId) => dispose(current, instanceId))
      cancelled.enqueue(key.parent, Report({ instanceId: key.instanceId, event: Panicked(error) }), None)
    }

  pure def panic(endpoint: Endpoint, key: InstanceKey): Endpoint = panicWith(endpoint, key, problem("tag:katari-lang.dev,2026:error:panic"))

  /// 手放す grant を、自分が起動した instance がまだ持っている（条件 I3 の違反）。
  /// derive の応答を待っている引数も、持っているものとして数える。
  pure def stillLent(endpoint: Endpoint, key: InstanceKey, leaving: Set[GrantUri]): bool =
    spawnedFrom(endpoint, key).exists(instanceId => {
      pure val row = endpoint.started.get(instanceId)
      leaving.contains(row.component) or row.arguments.exists(argument =>
        match argument.source {
          | Borrowed(grant) => leaving.contains(grant)
          | Own(_) => false
        })
    })

  /// 上の層が、最新の revision の反映を終えたと宣言できる。手放す grant を使う送信が、すべて終わっている。
  pure def mayCommitRevision(endpoint: Endpoint, key: InstanceKey): bool = {
    pure val hosted = endpoint.hosted.get(key)
    and {
      hosted.status == Working,
      hosted.latestRevision > hosted.appliedRevision,
      pendingUses(endpoint, key).intersect(closing(hosted)) == Set(),
    }
  }

  /// 上の層が、最新の revision の反映を終えたと宣言する。
  pure def applyRevision(endpoint: Endpoint, key: InstanceKey, revision: int): Endpoint = {
    pure val hosted = endpoint.hosted.get(key)
    if (revision != hosted.latestRevision) endpoint
    else if (stillLent(endpoint, key, closing(hosted))) panic(endpoint, key)
    else {
      ...endpoint,
      hosted: endpoint.hosted.set(key, {
        ...hosted,
        appliedRevision: hosted.latestRevision, waitingForUses: false,
        heldArguments: hosted.latestArguments,
      }),
    }.enqueue(key.parent, Report({ instanceId: key.instanceId, event: Revised(hosted.latestRevision) }), None)
  }

  pure def commitRevision(endpoint: Endpoint, key: InstanceKey, revision: int): Endpoint =
    if (not(endpoint.hosted.has(key))) endpoint
    else {
      pure val hosted = endpoint.hosted.get(key)
      if (hosted.status != Working or revision != hosted.latestRevision or revision <= hosted.appliedRevision) endpoint
      else if (stillLent(endpoint, key, closing(hosted))) panic(endpoint, key)
      else if (mayCommitRevision(endpoint, key)) applyRevision(endpoint, key, revision)
      else { ...endpoint, hosted: endpoint.hosted.set(key, { ...hosted, waitingForUses: true }) }
    }

  /// 古い版の宣言を新しい版に流用しない。新しい受理で waitingForUses は消える。
  pure def resumeRevision(endpoint: Endpoint, owner: Option[InstanceKey]): Endpoint =
    match owner {
      | None => endpoint
      | Some(key) =>
          match endpoint.hosted.lookup(key) {
            | None => endpoint
            | Some(hosted) =>
                if (hosted.waitingForUses and mayCommitRevision(endpoint, key))
                  applyRevision(endpoint, key, hosted.latestRevision)
                else endpoint
          }
    }

  /// 上の層が、解放処理を終えたと宣言する。残っている子孫に dispose を送る。
  pure def commitDispose(endpoint: Endpoint, key: InstanceKey): Endpoint = {
    pure val committed = { ...endpoint, hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, disposeCommitted: true }) }
    spawnedFrom(committed, key).fold(committed, (current, instanceId) => dispose(current, instanceId))
  }

  /// instance を終えられる。親が dispose を送ってきていて、子孫がすべて終わり、代わりに送った種別のメソッドの
  /// 送信もすべて終わっている。
  pure def mayFinishDispose(endpoint: Endpoint, key: InstanceKey): bool = and {
    endpoint.hosted.get(key).status == Disposing,
    endpoint.hosted.get(key).disposeCommitted,
    endpoint.hosted.get(key).released,
    spawnedFrom(endpoint, key) == Set(),
    pendingUses(endpoint, key) == Set(),
  }

  pure def endInstance(endpoint: Endpoint, key: InstanceKey, outcome: Outcome): Endpoint = {
    pure val closed = remember(endpoint.issuer.clock, key.instanceId, endpoint.closedInstances, key)
    { ...endpoint, hosted: endpoint.hosted.without(key), closedInstances: closed }
      .enqueue(key.parent, Report({ instanceId: key.instanceId, event: Disposed(outcome) }), None)
  }

  pure def finishDispose(endpoint: Endpoint, key: InstanceKey): Endpoint =
    endInstance(endpoint, key, match endpoint.hosted.get(key).failure {
      | None => Completed
      | Some(error) => Crashed(error)
    })

  // ---- 届いたリクエストの処理 ----

  type Handled = { endpoint: Endpoint, answer: Answer }

  /// 同じ (親, instance) の init は、二度目以降は何もせず受理する。この判定は、component の grant の
  /// 検証より先に行う（grant が失効した後の再送に 1103 を返すと、親は起動していないと誤解する）。
  pure def handleInit(endpoint: Endpoint, sender: Did, component: GrantUri, instanceId: int, arguments: Set[GrantUri], accepts: bool): Handled = {
    pure val key = { parent: sender, instanceId: instanceId }
    pure val error = creationError(endpoint.issuer.clock, instanceId, endpoint.closedInstances.contains(key))
    if (endpoint.hosted.has(key))
      { endpoint: endpoint, answer: if (endpoint.hosted.get(key).component == component) Done else Declined(INSTANCE_ID_REUSED) }
    else match error {
      | Some(code) => { endpoint: endpoint, answer: Declined(code) }
      | None => match check(endpoint.issuer, component, sender) {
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
                    appliedRevision: 0, failure: None,
                    latestRevision: 0,
                    latestArguments: arguments,
                    heldArguments: arguments,
                    status: Working,
                    disposeCommitted: false, waitingForUses: false,
                    released: false,
                  }),
                },
                answer: Done,
              }
      }
    }
  }

  /// 子は、受け取った revise のうち最大の revision だけを持つ。古いものと、停止中に届いたものは、受理して捨てる。
  pure def handleRevise(endpoint: Endpoint, sender: Did, instanceId: int, revision: int, arguments: Set[GrantUri], accepts: bool): Handled = {
    pure val key = { parent: sender, instanceId: instanceId }
    match endpoint.hosted.lookup(key) {
      | None => { endpoint: endpoint, answer: Declined(UNKNOWN_INSTANCE) }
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
                      latestRevision: revision, waitingForUses: false,
                      latestArguments: arguments,
                      heldArguments: hosted.heldArguments.union(arguments),
                    }),
                  },
                  answer: Done,
                }
          }
    }
  }

  pure def handleDispose(endpoint: Endpoint, sender: Did, instanceId: int): Handled = {
    pure val key = { parent: sender, instanceId: instanceId }
    match endpoint.hosted.lookup(key) {
      | None => {
          pure val reporting = endpoint.outbox.keys().exists(id => {
            pure val entry = endpoint.outbox.get(id)
            entry.receiver == sender and outstanding(entry.delivery) and (match entry.message {
              | Report(report) => report.instanceId == instanceId and
                  (match report.event { | Disposed(_) => true | _ => false })
              | _ => false
            })
          })
          if (endpoint.closedInstances.contains(key) or reporting) { endpoint: endpoint, answer: Done }
          else if (expired(endpoint.issuer.clock, instanceId))
            { endpoint: endInstance(endpoint, key, Indeterminate), answer: Done }
          else if (ahead(endpoint.issuer.clock, instanceId)) { endpoint: endpoint, answer: Declined(CLOCK_AHEAD) }
          else { endpoint: endInstance(endpoint, key, NeverStarted), answer: Done }
        }
      | Some(hosted) => {
          endpoint: { ...endpoint, hosted: endpoint.hosted.set(key, { ...hosted, status: Disposing, released: true }) },
          answer: Done,
        }
    }
  }

  /// 報告の受理と同じトランザクションで、遷移前の行から通知を取り出す。
  /// 早期通知が先なら印を付け、終了が先なら行を消す。どちらの順でも一度しか通知しない。
  pure def childFailure(endpoint: Endpoint, sender: Did, instanceId: int, event: Event): Option[Problem] =
    match endpoint.started.lookup(instanceId) {
      | None => None
      | Some(row) =>
          if (row.child != sender or row.panicked) None
          else match event {
            | Panicked(error) => Some(error)
            | Disposed(outcome) => match outcome { | Crashed(error) => Some(error) | _ => None }
            | _ => None
          }
    }

  pure def handleReport(endpoint: Endpoint, sender: Did, instanceId: int, event: Event): Handled =
    match endpoint.started.lookup(instanceId) {
      | None => { endpoint: endpoint, answer: Declined(UNKNOWN_INSTANCE) }
      | Some(row) =>
          if (row.child != sender) { endpoint: endpoint, answer: Declined(UNKNOWN_INSTANCE) }
          else match event {
            | Revised(revision) =>
                if (revision <= 0 or revision > row.sentRevision) { endpoint: endpoint, answer: Declined(INVALID_PARAMS) }
                else {
                  endpoint: prune({
                    ...endpoint,
                    started: endpoint.started.set(instanceId, {
                      ...row,
                      acknowledgedRevision: maximum(row.acknowledgedRevision, revision),
                    }),
                  }, instanceId),
                  answer: Done,
                }
            // 子が失敗した。上の層に知らせ、子が終われるように dispose を送る。
            | Panicked(_) => {
                endpoint: dispose({ ...endpoint, started: endpoint.started.set(instanceId, { ...row, panicked: true }) }, instanceId),
                answer: Done,
              }
            | Disposed(outcome) => {
                endpoint: { ...remove(endpoint, instanceId), lastEnd: Some({ instanceId: instanceId, outcome: outcome }) },
                answer: Done,
              }
          }
    }

  pure def handleDerive(endpoint: Endpoint, sender: Did, request: DeriveRequest): Handled = {
    pure val derived = derive(endpoint.issuer, sender, request)
    match derived.failure {
      | Some(code) => { endpoint: endpoint, answer: Declined(code) }
      | None => { endpoint: { ...endpoint, issuer: derived.issuer }, answer: Done }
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
      | Init(init) => handleInit(endpoint, sender, init.component, init.instanceId, init.arguments, accepts)
      | Revise(change) => handleRevise(endpoint, sender, change.instanceId, change.revision, change.arguments, accepts)
      | Dispose(instanceId) => handleDispose(endpoint, sender, instanceId)
      | Report(report) => handleReport(endpoint, sender, report.instanceId, report.event)
      | Derive(request) => handleDerive(endpoint, sender, request)
      | Revoke(grant) => handleRevoke(endpoint, sender, grant)
      | Use(grant) => handleUse(endpoint, sender, grant)
    }

  // ---- 届いた応答の処理 ----

  pure def rejectedOperation(endpoint: Endpoint, instanceId: int, operation: Operation, code: int): Endpoint =
    { ...endpoint, lastRejection: Some({ instanceId: instanceId, operation: operation, code: code }) }

  pure def initAnswered(endpoint: Endpoint, instanceId: int, answer: Answer): Endpoint =
    if (not(endpoint.started.has(instanceId))) endpoint
    else match answer {
      | Declined(code) => {
          pure val removed = remove(endpoint, instanceId)
          if (Set(CREATION_EXPIRED, ALREADY_CLOSED).contains(code))
            { ...removed, lastEnd: Some({ instanceId: instanceId, outcome: Indeterminate }) }
          else rejectedOperation(removed, instanceId, Startup, code)
        }
      | _ => flush({ ...endpoint, started: endpoint.started.setBy(instanceId, row => { ...row, initialized: true }) }, instanceId)
    }

  /// 新しい希望状態を準備中なら、古い要求への拒否で子を停止しない。
  pure def reviseAnswered(endpoint: Endpoint, instanceId: int, revision: int, answer: Answer): Endpoint =
    match endpoint.started.lookup(instanceId) {
      | None => endpoint
      | Some(row) =>
          if (row.unsent or row.disposeRequested or revision != row.sentRevision or revision <= row.acknowledgedRevision) endpoint
          else match answer {
            | Declined(code) => if (code == UNKNOWN_INSTANCE) endpoint
                else dispose(rejectedOperation(endpoint, instanceId, Update(revision), code), instanceId)
            | Done => endpoint
          }
    }

  /// 報告に 1201 が返ったら、親はもうこの instance を知らない。自分で終わらせる。
  pure def reportAnswered(endpoint: Endpoint, key: InstanceKey, answer: Answer): Endpoint =
    if (answer == Declined(UNKNOWN_INSTANCE) and endpoint.hosted.has(key))
      { ...endpoint, hosted: endpoint.hosted.setBy(key, hosted => { ...hosted, status: Disposing, released: true }) }
    else endpoint

  /// derive の応答。
  ///   - 登録の確認を得たら、その要求で予約した URI を子に渡せる。
  ///   - 取り消し済みの応答は receiveAnswer が捨てる。
  ///   - 必要な委譲の拒否は該当する起動か更新の拒否にする。起動に参加した計算は停止しない。
  pure def deriveAnswered(endpoint: Endpoint, request: DeriveRequest, response: Answer): Endpoint = {
    pure val expected = derivedUri(endpoint.self, request)
    pure val waiting = endpoint.started.keys().filter(instanceId =>
      endpoint.started.get(instanceId).arguments.exists(argument => argument.grant == expected))
    match response {
      | Done =>
          waiting.fold(endpoint, (current, instanceId) =>
            flush({
              ...current,
              started: current.started.setBy(instanceId, row => {
                ...row,
                arguments: row.arguments.map(argument =>
                  if (argument.grant == expected) { ...argument, registered: true } else argument),
              }),
            }, instanceId))
      | Declined(code) =>
          waiting.fold(endpoint, (current, instanceId) => {
            pure val operation = if (current.started.get(instanceId).sentRevision < 0) Startup else PreparingUpdate
            dispose(rejectedOperation(current, instanceId, operation, code), instanceId)
          })
    }
  }

  /// 結果を待たない送信。拒否と、応答がなく相手の処理結果が分からない場合を区別する。
  pure def failUse(endpoint: Endpoint, owner: Option[InstanceKey], error: Problem): Endpoint =
    match owner {
      | Some(key) => panicWith(endpoint, key, error)
      | None => endpoint
    }

  pure def useAnswered(endpoint: Endpoint, owner: Option[InstanceKey], answer: Answer): Endpoint =
    match answer {
      | Declined(_) => failUse(endpoint, owner, problem("tag:katari-lang.dev,2026:error:operation-rejected"))
      | Done => resumeRevision(endpoint, owner)
    }

  /// 再送の期限を過ぎた送信を諦める。送り続けるものは諦めない。拒否されたときと同じく、instance は panic を起こす。
  pure def abandon(endpoint: Endpoint, id: int): Endpoint = {
    pure val entry = endpoint.outbox.get(id)
    if (entry.persistent or not(outstanding(entry.delivery))) endpoint
    else failUse(
      { ...endpoint, outbox: endpoint.outbox.set(id, { ...entry, delivery: if (entry.delivery == Preparing) Cancelled else Abandoned }) },
      entry.owner,
      if (entry.delivery == Preparing) problem("tag:katari-lang.dev,2026:error:delivery-failed")
      else problem("tag:katari-lang.dev,2026:error:delivery-unknown"))
  }

  /// 明示的な後始末の拒否は送信記録で運用者に示す。受理や終了とは見なさない。
  pure def cleanupRejection(entry: Outgoing): Option[int] =
    match entry.delivery {
      | Answered(answer) => match answer {
          | Declined(code) => match entry.message {
              | Revoke(_) => Some(code)
              | Dispose(_) => Some(code)
              | _ => None
            }
          | Done => None
        }
      | _ => None
    }

  pure def receiveAnswer(endpoint: Endpoint, id: int, answer: Answer): Endpoint =
    match endpoint.outbox.lookup(id) {
      | None => endpoint
      | Some(entry) =>
          if (entry.delivery != Pending) endpoint
          else {
            pure val recorded = { ...endpoint, outbox: endpoint.outbox.set(id, { ...entry, delivery: Answered(answer) }) }
            match entry.message {
              | Init(init) => initAnswered(recorded, init.instanceId, answer)
              | Revise(change) => reviseAnswered(recorded, change.instanceId, change.revision, answer)
              | Report(report) => reportAnswered(recorded, { parent: entry.receiver, instanceId: report.instanceId }, answer)
              | Derive(request) => deriveAnswered(recorded, request, answer)
              | Use(_) => useAnswered(recorded, entry.owner, answer)
              | _ => recorded
            }
          }
    }
}
