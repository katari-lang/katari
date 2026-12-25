// -*- mode: Bluespec; -*-
/// HTTP binding の分割配送（§1.7）。tus 1.0.0 で JSON-RPC リクエスト全体を運ぶ。
/// バイト列は不変の値であり、List は意味を表す。実装はファイルなどに置いてよい。
module transfer {
  import common.* from "./common"
  import auth.* from "./auth"

  type Bytes = List[int]

  /// Location を絶対 URL に直し、末尾の /uploads/<id> を取り除いた URL を比べる。
  /// 検証後の転送先は、最初に解決したエンドポイントの中に限る。
  pure def acceptsLocation(endpoint: Location, base: Url): bool = endpoint == At(base)

  type Upload = { sender: Did, length: int, content: Bytes, touched: int }
  /// 一つの受信者の状態。削除済みの Location を再利用しない。
  type Store = { next: int, uploads: int -> Upload }
  pure val emptyStore: Store = { next: 1, uploads: Map() }

  /// 各操作の前に auth.verify でその HTTP リクエストを検証する。
  /// 一時コピーの名前は Ref ではなく、作成した DID だけが使える。
  pure def findUpload(store: Store, verdict: Verdict, location: int): Option[Upload] =
    match store.uploads.lookup(location) {
      | Some(upload) => if (verdict == Accepted(upload.sender)) Some(upload) else None
      | None => None
    }

  /// tus Creation。容量が足りなければ作成しない。応答を失って再作成しても RPC は始まらない。
  pure def create(store: Store, verdict: Verdict, total: int, now: int): Store =
    match verdict {
      | Refused(_) => store
      | Accepted(sender) =>
          if (total < 0) store
          else {
            next: store.next + 1,
            uploads: store.uploads.put(store.next, { sender: sender, length: total, content: [], touched: now }),
          }
    }

  /// HEAD は確定済みの接頭辞の長さを返す。PATCH の応答を失ったらここから再開する。
  pure def offset(store: Store, verdict: Verdict, location: int): Option[int] =
    match findUpload(store, verdict, location) {
      | Some(upload) => Some(upload.content.length())
      | None => None
    }

  type Patched = { store: Store, status: int }

  /// PATCH はオフセットの照合と追記を不可分に行う。最後の PATCH も受理の手ではない。
  pure def patch(store: Store, verdict: Verdict, location: int, start: int, part: Bytes, limit: int, now: int): Patched =
    match findUpload(store, verdict, location) {
      | None =>
          match verdict {
            | Refused(_) => { store: store, status: respond({ carriesToken: true, contentTypeIsJson: false }, verdict).status }
            | Accepted(_) => { store: store, status: 404 }
          }
      | Some(upload) =>
          if (start != upload.content.length()) { store: store, status: 409 }
          else if (part.length() > limit or start + part.length() > upload.length) { store: store, status: 413 }
          else {
            pure val appended = { ...upload, content: upload.content.concat(part), touched: now }
            { store: { ...store, uploads: store.uploads.set(location, appended) }, status: 204 }
          }
    }

  /// DELETE・無操作による回収は配送中のコピーにだけ作用する。
  pure def discard(store: Store, verdict: Verdict, location: int): Store =
    if (findUpload(store, verdict, location) == None) store
    else { ...store, uploads: store.uploads.without(location) }

  pure def collect(store: Store, now: int, idleLimit: int): Store = {
    pure val kept = store.uploads.keys().filter(location => now - store.uploads.get(location).touched < idleLimit)
    { ...store, uploads: kept.mapBy(location => store.uploads.get(location)) }
  }

  /// 上限が異なる相手に、拒否された大きさのまま再送しない。
  type Attempt = DirectPost | Creation | AppendPart(int)
  type Recovery = StartUpload | ResumeWithLimit(int) | ExceedsCapacity

  pure def after413(attempt: Attempt, supportsCreation: bool): Recovery =
    match attempt {
      | DirectPost => if (supportsCreation) StartUpload else ExceedsCapacity
      | Creation => ExceedsCapacity
      | AppendPart(count) => if (count <= 1) ExceedsCapacity else ResumeWithLimit(count / 2)
    }

  type Source = Inline(Bytes) | Staged(int)
  type Resolved = Ready({ sender: Did, content: Bytes }) | Missing | Incomplete | TooLarge | AuthDenied(AuthError)

  /// 通常の POST と、完成した一時コピーを指定する POST の合流点。
  /// Ready の内容だけを JSON として読み、rpc.admit に渡す。両経路で同じ重複排除表を使う。
  pure def resolve(store: Store, verdict: Verdict, source: Source, limit: int): Resolved =
    match verdict {
      | Refused(error) => AuthDenied(error)
      | Accepted(sender) =>
          match source {
            | Inline(content) =>
                if (content.length() > limit) TooLarge else Ready({ sender: sender, content: content })
            | Staged(location) =>
                match findUpload(store, verdict, location) {
                  | None => Missing
                  | Some(upload) =>
                      if (upload.content.length() != upload.length) Incomplete
                      else Ready({ sender: sender, content: upload.content })
                }
          }
    }

  run locationTest = {
    pure val base = { origin: "https://bob.example", path: "/katari" }
    pure val endpoint = locate(exampleDirectory, "did:web:bob")
    assert(and {
      acceptsLocation(endpoint, base),
      not(acceptsLocation(NoRoute, base)),
      not(acceptsLocation(endpoint, { ...base, origin: "https://other.example" })),
      not(acceptsLocation(endpoint, { ...base, path: "/other" })),
    })
  }

  pure val owner = Accepted("alice")
  pure val stranger = Accepted("bob")
  pure val created = create(emptyStore, owner, 3, 0)
  pure val prefix = patch(created, owner, 1, 0, [10, 11], 2, 1).store
  pure val finished = patch(prefix, owner, 1, 2, [12], 2, 2).store

  run smallerPeerLimitTest =
    assert(and {
      resolve(emptyStore, owner, Inline([10, 11, 12]), 2) == TooLarge,
      after413(DirectPost, false) == ExceedsCapacity,
      after413(DirectPost, true) == StartUpload,
      after413(AppendPart(5), true) == ResumeWithLimit(2),
      after413(AppendPart(2), true) == ResumeWithLimit(1),
      after413(AppendPart(1), true) == ExceedsCapacity,
      after413(Creation, true) == ExceedsCapacity,
      resolve(finished, owner, Staged(1), 2) == Ready({ sender: "alice", content: [10, 11, 12] }),
    })

  run resumeTest =
    assert(and {
      resolve(prefix, owner, Staged(1), 2) == Incomplete,
      patch(prefix, owner, 1, 0, [10, 11], 2, 2) == { store: prefix, status: 409 },
      patch(prefix, owner, 1, 2, [12, 13], 2, 2) == { store: prefix, status: 413 },
      patch(created, owner, 1, 0, [10, 11, 12], 2, 1) == { store: created, status: 413 },
      offset(prefix, owner, 1) == Some(2),
      offset(finished, owner, 1) == Some(3),
      resolve(finished, owner, Staged(1), 2) == resolve(emptyStore, owner, Inline([10, 11, 12]), 3),
    })

  run checkSenderOnEachRequestTest =
    assert(and {
      create(emptyStore, Refused(Stale), 3, 0) == emptyStore,
      offset(prefix, stranger, 1) == None,
      patch(prefix, stranger, 1, 2, [99], 2, 2) == { store: prefix, status: 404 },
      patch(prefix, Refused(Stale), 1, 2, [12], 2, 2) == { store: prefix, status: 401 },
      patch(prefix, Refused(Unavailable), 1, 2, [12], 2, 2) == { store: prefix, status: 503 },
      discard(prefix, stranger, 1) == prefix,
      resolve(finished, stranger, Staged(1), 2) == Missing,
      resolve(finished, Refused(Stale), Staged(1), 2) == AuthDenied(Stale),
    })

  /// 長い転送の開始時の検証結果は、確定の時刻の認証には使えない。
  run authenticateAgainTest = {
    pure val old = honestToken("alice", "carol", 0, 5, PROTOCOL_VERSION)
    pure val fresh = honestToken("alice", "carol", 6, 5, PROTOCOL_VERSION)
    assert(and {
      resolve(finished, verify(exampleVerifier, 6, old), Staged(1), 2) == AuthDenied(Stale),
      resolve(finished, verify(exampleVerifier, 6, fresh), Staged(1), 2) == Ready({ sender: "alice", content: [10, 11, 12] }),
    })
  }

  run collectionTest = {
    pure val removed = collect(finished, 5, 3)
    pure val replacement = create(removed, owner, 3, 6)
    assert(and {
      collect(finished, 4, 3) == finished,
      resolve(removed, owner, Staged(1), 2) == Missing,
      resolve(replacement, owner, Staged(1), 2) == Missing,
      resolve(replacement, owner, Staged(2), 2) == Incomplete,
      patch(discard(prefix, owner, 1), owner, 1, 2, [12], 2, 3).status == 404,
    })
  }
}
