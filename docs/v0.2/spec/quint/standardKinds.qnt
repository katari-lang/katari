// -*- mode: Bluespec; -*-
/// 標準の種別。Katari が標準として提供するリソースの種別（sink、blob）を定める。
///
/// どちらのメソッドも、resource の enter で受理してから、種別ごとの検査を行う。
/// params と result の形は ../schema/katari-protocol.schema.json が定める。
module standardKinds {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"

  // ---- sink ----

  /// 一方向のイベントの受け口。型引数を一つとり、それがイベントの型である。
  /// issuer は sink ごとにイベントの型を持つ。届いたイベントの処理は、上の層が持つ。
  /// イベントにバイト列を入れるべきでない。バイト列は blob として渡す。
  type Sink[e] = {
    // 受理したイベント。受理は「処理を終えた」を意味しない。
    accepted: List[e],
  }

  /// sink/emit。冪等でないので、送信者は再送の期限を過ぎたら送らない。
  /// issuer は、失効・型の不一致・一時的な障害・内部エラー以外の理由で拒否してはならない。
  /// 流量の制限は、一時的な障害（503、または 2001）で表す。
  pure def emit(issuer: Issuer, sink: Sink[e], sender: Did, uri: GrantUri, carriesReference: bool, conforms: bool, event: e): { sink: Sink[e], failure: Option[int] } =
    match enter(issuer, sender, uri, "sink", carriesReference) {
      | Barred(code) => { sink: sink, failure: Some(code) }
      | Entered(_) =>
          // イベントの型に合わなければ、受理する前に拒否する。
          if (not(conforms)) { sink: sink, failure: Some(INVALID_PARAMS) }
          else { sink: { accepted: sink.accepted.append(event) }, failure: None }
    }

  // ---- blob ----

  /// バイト列。型引数はとらない。置き場（外部ストレージなど）は実装が決める。
  /// issuer は、blob の内容を変えてはならない。fetch は内容を読むだけで、blob を変える操作はない。
  /// 書き込みは、相手に blob の Ref を渡して取りに行かせる形で表す。
  type Blob = { content: List[int] }

  type Fetched = Chunk({ data: List[int], total: int }) | Unfetched(int)

  /// blob/fetch。指定した範囲のバイト列と、全体の大きさを返す。
  ///   - offset を省略したら 0、length（ここでは extent）を省略したら limit とする。
  ///   - 一度に返すのは limit バイトまでで、それより長い指定は切り詰める。
  ///     大きなバイト列は、返ってきた長さだけ offset を進めて、続きを取得する。
  ///   - offset が全体の大きさを超えるか、負の値があれば、拒否する。
  pure def fetch(issuer: Issuer, blob: Blob, sender: Did, uri: GrantUri, offset: Option[int], extent: Option[int], limit: int): Fetched =
    match enter(issuer, sender, uri, "blob", false) {
      | Barred(code) => Unfetched(code)
      | Entered(_) => {
          pure val total = blob.content.length()
          pure val start = match offset { | Some(given) => given | None => 0 }
          pure val wanted = match extent { | Some(given) => given | None => limit }
          if (start < 0 or start > total or wanted < 0) Unfetched(INVALID_PARAMS)
          else {
            pure val capped = if (wanted > limit) limit else wanted
            pure val end = if (start + capped > total) total else start + capped
            Chunk({ data: blob.content.slice(start, end), total: total })
          }
        }
    }

  // ---- 検査 ----

  pure val exampleSinkResource: Resource = { issuer: "alice", kind: "sink", name: "events" }
  pure val exampleBlobResource: Resource = { issuer: "alice", kind: "blob", name: "report" }
  pure val sinkIssued = issue({ self: "alice", grants: Map(), next: 1 }, exampleSinkResource, "bob")
  pure val bothIssued = issue(sinkIssued.issuer, exampleBlobResource, "bob")
  pure val exampleIssuer = bothIssued.issuer
  pure val sinkUri = sinkIssued.uri
  pure val blobUri = bothIssued.uri
  pure val emptySink: Sink[str] = { accepted: [] }
  pure val exampleBlob: Blob = { content: [10, 11, 12, 13, 14, 15, 16] }

  run emitAcceptsTest =
    assert(emit(exampleIssuer, emptySink, "bob", sinkUri, false, true, "hello") == { sink: { accepted: ["hello"] }, failure: None })

  run emitChecksBeforeAcceptingTest =
    assert(and {
      emit(exampleIssuer, emptySink, "carol", sinkUri, false, true, "hello") == { sink: emptySink, failure: Some(UNAUTHORIZED) },
      emit(exampleIssuer, emptySink, "bob", blobUri, false, true, "hello") == { sink: emptySink, failure: Some(NO_METHOD) },
      emit(exampleIssuer, emptySink, "bob", sinkUri, true, true, "hello") == { sink: emptySink, failure: Some(INVALID_PARAMS) },
      emit(exampleIssuer, emptySink, "bob", sinkUri, false, false, "hello") == { sink: emptySink, failure: Some(INVALID_PARAMS) },
      emit(revokeLocally(exampleIssuer, sinkUri.grant), emptySink, "bob", sinkUri, false, true, "hello") == { sink: emptySink, failure: Some(REVOKED) },
    })

  run fetchReturnsRangeTest =
    assert(and {
      fetch(exampleIssuer, exampleBlob, "bob", blobUri, None, None, 3) == Chunk({ data: [10, 11, 12], total: 7 }),
      fetch(exampleIssuer, exampleBlob, "bob", blobUri, Some(2), Some(2), 3) == Chunk({ data: [12, 13], total: 7 }),
      fetch(exampleIssuer, exampleBlob, "bob", blobUri, Some(5), Some(9), 3) == Chunk({ data: [15, 16], total: 7 }),
      fetch(exampleIssuer, exampleBlob, "bob", blobUri, Some(7), None, 3) == Chunk({ data: [], total: 7 }),
      fetch(exampleIssuer, exampleBlob, "bob", blobUri, Some(8), None, 3) == Unfetched(INVALID_PARAMS),
      fetch(exampleIssuer, exampleBlob, "bob", sinkUri, None, None, 3) == Unfetched(NO_METHOD),
      fetch(exampleIssuer, exampleBlob, "carol", blobUri, None, None, 3) == Unfetched(UNAUTHORIZED),
    })

  /// 返ってきた長さだけ offset を進めて取得を続けると、全体が得られる。
  run fetchReassemblesTest = {
    pure val collected = 0.to(6).fold({ offset: 0, data: [] }, (state, _) =>
      match fetch(exampleIssuer, exampleBlob, "bob", blobUri, Some(state.offset), None, 3) {
        | Chunk(chunk) => { offset: state.offset + chunk.data.length(), data: state.data.concat(chunk.data) }
        | Unfetched(_) => state
      })
    assert(collected.data == exampleBlob.content)
  }
}
