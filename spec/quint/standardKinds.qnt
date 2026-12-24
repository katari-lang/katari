// -*- mode: Bluespec; -*-
/// 標準の種別。Katari が標準として提供するリソースの種別（sink）を定める。
///
/// resource の enter で受理してから、種別ごとの検査を行う。
/// params と result の形は ../schema/katari-protocol.schema.json が定める。
module standardKinds {
  import common.* from "./common"
  import auth.* from "./auth"
  import resource.* from "./resource"

  /// 一方向のイベントの受け口。型引数を一つとり、それがイベントの型である。
  /// issuer は sink ごとにイベントの型を持つ。届いたイベントの処理は、上の層が持つ。
  /// Bytes もデータである。受理した値は転送用の一時コピーを消した後も使える。
  type Sink[e] = {
    // 上の層に渡す値の列。送信者は grant の検査にだけ使う。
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

  // ---- 検査 ----

  pure val exampleSinkResource: Resource = { issuer: "alice", kind: "sink", resourceId: "events" }
  pure val exampleComponentResource: Resource = { issuer: "alice", kind: "component", resourceId: "report" }
  pure val sinkIssued = issue(emptyIssuer("alice"), exampleSinkResource, "bob")
  pure val bothIssued = issue(sinkIssued.issuer, exampleComponentResource, "bob")
  pure val exampleIssuer = bothIssued.issuer
  pure val sinkUri = sinkIssued.uri
  pure val componentUri = bothIssued.uri
  pure val emptySink: Sink[str] = { accepted: [] }

  run emitAcceptsTest =
    assert(emit(exampleIssuer, emptySink, "bob", sinkUri, false, true, "hello") == { sink: { accepted: ["hello"] }, failure: None })

  /// 二人が同じ値を送ると、上の層は同じ値を二回受け取る。grant はそれぞれ検査する。
  run holdersDeliverValuesTest = {
    pure val second = issue(exampleIssuer, exampleSinkResource, "carol")
    pure val first = emit(second.issuer, emptySink, "bob", sinkUri, false, true, "hello")
    pure val both = emit(second.issuer, first.sink, "carol", second.uri, false, true, "hello")
    assert(and {
      both.sink.accepted == ["hello", "hello"],
      emit(second.issuer, emptySink, "bob", second.uri, false, true, "hello").failure == Some(UNAUTHORIZED),
    })
  }

  run emitChecksBeforeAcceptingTest =
    assert(and {
      emit(exampleIssuer, emptySink, "carol", sinkUri, false, true, "hello") == { sink: emptySink, failure: Some(UNAUTHORIZED) },
      emit(exampleIssuer, emptySink, "bob", componentUri, false, true, "hello") == { sink: emptySink, failure: Some(NO_METHOD) },
      emit(exampleIssuer, emptySink, "bob", sinkUri, true, true, "hello") == { sink: emptySink, failure: Some(INVALID_PARAMS) },
      emit(exampleIssuer, emptySink, "bob", sinkUri, false, false, "hello") == { sink: emptySink, failure: Some(INVALID_PARAMS) },
      emit(revokeLocally(exampleIssuer, sinkUri.key), emptySink, "bob", sinkUri, false, true, "hello") == { sink: emptySink, failure: Some(REVOKED) },
    })
}
