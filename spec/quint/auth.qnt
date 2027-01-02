// -*- mode: Bluespec; -*-
/// 認証層。エンドポイントの識別、送り先の特定、トークンの検証、HTTP binding を定める。
///
/// 署名・DID 文書・JWT の符号化は扱わない。トークンは、検証の各段階が見る事実を並べた
/// レコードとして表す。データの形（DID、DID 文書、トークンのヘッダとクレーム、Problem Details）は
/// ../schema/katari-protocol.schema.json が定める。
module auth {
  pure val PROTOCOL_VERSION = 1
  import common.* from "./common"

  /// エンドポイントの識別子は DID である。方式は did:key（Ed25519）と did:web の二つで、後の版で足すことがある。
  /// 実装は、DID を中身を解釈しない文字列として扱い、公開鍵は常に DID 文書から得る。
  type Did = str

  type DidMethod = DidKey | DidWeb | OtherMethod

  // ---- 送り先の特定 ----

  type Url = { origin: str, path: str }

  /// 取得できた DID 文書のうち、送り先の特定に使う部分。
  ///   - did:key の文書は DID から組み立てる。通信せず、送り先を持たない。
  ///   - did:web の文書は、DID が示す場所（パスがなければ /.well-known/）の did.json を取得する。
  ///     送り先は、id が <DID>#katari、type が KatariEndpoint の service に載る。
  type Document = { fetchedFrom: Url, endpoint: Option[Url] }

  /// 運用者の設定と、今の解決の結果。
  type Directory = {
    // Policy：通信を許可する DID。方式を問わず、通信する相手はすべてここに載せる。既定は空である。
    policy: Set[Did],
    // Peers：送り先の URL。経路だけを決め、許可は兼ねない。did:key の送り先はここでしか与えられない。
    peers: Did -> Url,
    methods: Did -> DidMethod,
    // 今、取得できる DID 文書。
    documents: Did -> Document,
  }

  type Location = At(Url) | NotPermitted | NoRoute | Unresolvable

  /// 送り先の URL を決める。エンドポイントが接続してよいのは、ここで得た URL だけである。
  ///   - 第三者から受け取った値（Ref など）から接続先を得てはならない。
  ///   - Policy にない DID の文書は取得しない。
  ///   - service の URL が、文書を取得した URL と同じオリジン（スキーム、ホスト、ポート）でなければ、用いない。
  ///   - 文書の取得でも、得た URL への接続でも、TLS の証明書の検証を省かず、HTTP のリダイレクトに従わない。
  /// NotPermitted と NoRoute は設定の誤りとして失敗させる。Unresolvable は文書を今は取得できないという
  /// 一時的な障害で、送信を待たせる。
  pure def locate(directory: Directory, did: Did): Location =
    if (not(directory.policy.contains(did))) NotPermitted
    else if (directory.peers.has(did)) At(directory.peers.get(did))
    else match directory.methods.get(did) {
      | DidWeb =>
          match directory.documents.lookup(did) {
            | None => Unresolvable
            | Some(document) =>
                match document.endpoint {
                  | None => NoRoute
                  | Some(url) => if (url.origin == document.fetchedFrom.origin) At(url) else NoRoute
                }
          }
      | _ => NoRoute
    }

  // ---- トークン ----

  type AuthError = Malformed | Unsupported | BadSignature | Misdirected | Stale | Unavailable

  type Verdict = Accepted(Did) | Refused(AuthError)

  /// 送信者が自分の鍵で署名し、リクエストごとに付ける JWT。Authorization ヘッダの値は、記録に残してはならない。
  type Token = {
    // JWS Compact として解釈でき、kid が絶対形の DID URL で、alg・typ・kid 以外のヘッダがない。
    parses: bool,
    // alg が Ed25519、typ が katari+jwt である。
    headerSupported: bool,
    // kid の # より前の DID。
    keyOwner: Did,
    // kid の鍵が、keyOwner の DID 文書の authentication に載っている。
    keyListed: bool,
    // 実際に署名した鍵の持ち主。
    signer: Did,
    // 必要なクレームがそろっている。
    claimsComplete: bool,
    issuer: Did,
    audience: Did,
    issuedAt: int,
    expiresAt: int,
    version: int,
  }

  type Verifier = {
    self: Did,
    // 運用者が通信を許可した DID。
    policy: Set[Did],
    // 受け付ける方式（did:key、did:web）の DID。
    supported: Set[Did],
    // 今、DID 文書を得られる DID。
    resolvable: Set[Did],
    maximumLifetime: int,
    clockSkew: int,
    version: int,
  }

  /// 検証は上から順に行い、最初に通らなかった段階の理由で拒否する。
  pure def verify(verifier: Verifier, now: int, token: Token): Verdict =
    if (not(token.parses)) Refused(Malformed)
    else if (not(token.headerSupported)) Refused(Unsupported)
    else if (not(verifier.supported.contains(token.keyOwner))) Refused(Unsupported)
    else if (not(verifier.policy.contains(token.keyOwner))) Refused(Unsupported)
    else if (not(verifier.resolvable.contains(token.keyOwner))) Refused(Unavailable)
    else if (not(token.keyListed)) Refused(BadSignature)
    else if (token.signer != token.keyOwner) Refused(BadSignature)
    else if (not(token.claimsComplete)) Refused(Malformed)
    else if (token.issuer != token.keyOwner) Refused(Malformed)
    else if (token.audience != verifier.self) Refused(Misdirected)
    else if (token.version != verifier.version) Refused(Unsupported)
    else if (token.expiresAt - token.issuedAt > verifier.maximumLifetime) Refused(Stale)
    else if (now < token.issuedAt - verifier.clockSkew) Refused(Stale)
    else if (now > token.expiresAt + verifier.clockSkew) Refused(Stale)
    else Accepted(token.keyOwner)

  /// 規則どおりに作ったトークン。
  pure def honestToken(sender: Did, receiver: Did, now: int, lifetime: int, version: int): Token = {
    parses: true,
    headerSupported: true,
    keyOwner: sender,
    keyListed: true,
    signer: sender,
    claimsComplete: true,
    issuer: sender,
    audience: receiver,
    issuedAt: now,
    expiresAt: now + lifetime,
    version: version,
  }

  // ---- HTTP binding ----

  /// 直接配送（分割配送は transfer.qnt）のリクエストは、locate で得た URL への POST である。Authorization: Bearer <トークン> を付け、
  /// 本文は JSON-RPC のリクエスト（Content-Type: application/json）とする。
  type HttpRequest = { carriesToken: bool, contentTypeIsJson: bool }

  type Challenge = Bearer | BearerInvalidToken

  type HttpResponse = {
    status: int,
    // 拒否の理由。application/problem+json で返す。
    problem: Option[AuthError],
    // 415 のときは HTTP 固有の unsupported-media-type を返す。
    unsupportedMediaType: bool,
    // WWW-Authenticate ヘッダ。401 には必ず付ける。
    challenge: Option[Challenge],
    // Retry-After を付けてよい。
    mayAdviseRetry: bool,
    // Cache-Control: no-store。すべての応答に付ける。
    forbidsStoring: bool,
  }

  /// 検証の結果を HTTP の応答にする。検証に通れば 200 で、本文は JSON-RPC の応答である（JSON-RPC のエラーも 200）。
  pure def respond(request: HttpRequest, verdict: Verdict): HttpResponse =
    match verdict {
      | Refused(error) =>
          match error {
            | Unavailable => {
                status: 503, problem: Some(error), unsupportedMediaType: false,
                challenge: None, mayAdviseRetry: true, forbidsStoring: true,
              }
            | _ => {
                status: 401, problem: Some(error), unsupportedMediaType: false,
                challenge: if (request.carriesToken) Some(BearerInvalidToken) else Some(Bearer),
                mayAdviseRetry: false, forbidsStoring: true,
              }
          }
      | Accepted(_) =>
          if (not(request.contentTypeIsJson)) {
            status: 415, problem: None, unsupportedMediaType: true,
            challenge: None, mayAdviseRetry: false, forbidsStoring: true,
          } else {
            status: 200, problem: None, unsupportedMediaType: false,
            challenge: None, mayAdviseRetry: false, forbidsStoring: true,
          }
    }

  /// 送信者と受信者の位置関係。
  type Placement = SameHost | ClosedNetwork | Internet

  type Transport = PlainHttp | EncryptedChannel | Https

  /// 通信経路の要件。機密性は輸送路に任せる。
  pure def permitsTransport(placement: Placement, transport: Transport): bool =
    match placement {
      | SameHost => true
      | ClosedNetwork => transport != PlainHttp
      | Internet => transport == Https
    }

  // ---- 検査 ----

  pure val exampleDirectory: Directory = {
    policy: Set("did:key:alice", "did:web:bob", "did:web:carol", "did:web:dave"),
    peers: Map("did:key:alice" -> { origin: "http://127.0.0.1:7000", path: "/katari" }),
    methods: Map("did:key:alice" -> DidKey, "did:web:bob" -> DidWeb, "did:web:carol" -> DidWeb, "did:web:dave" -> DidWeb, "did:web:erin" -> DidWeb),
    documents: Map(
      "did:web:bob" -> { fetchedFrom: { origin: "https://bob.example", path: "/.well-known/did.json" }, endpoint: Some({ origin: "https://bob.example", path: "/katari" }) },
      "did:web:carol" -> { fetchedFrom: { origin: "https://carol.example", path: "/.well-known/did.json" }, endpoint: Some({ origin: "https://jenkins.corp.internal", path: "/" }) },
      "did:web:erin" -> { fetchedFrom: { origin: "https://erin.example", path: "/.well-known/did.json" }, endpoint: Some({ origin: "https://erin.example", path: "/katari" }) },
    ),
  }

  run locatesByPeersTest =
    assert(locate(exampleDirectory, "did:key:alice") == At({ origin: "http://127.0.0.1:7000", path: "/katari" }))

  run locatesByDocumentTest =
    assert(locate(exampleDirectory, "did:web:bob") == At({ origin: "https://bob.example", path: "/katari" }))

  /// 文書と別のオリジンを指す service は用いない。
  run ignoresForeignOriginTest =
    assert(locate(exampleDirectory, "did:web:carol") == NoRoute)

  run waitsForUnresolvedDocumentTest =
    assert(locate(exampleDirectory, "did:web:dave") == Unresolvable)

  /// did:key の送り先は Peers でしか与えられない。
  run keyWithoutPeersHasNoRouteTest =
    assert(locate({ ...exampleDirectory, peers: Map() }, "did:key:alice") == NoRoute)

  /// Policy になければ、文書が取得できても送らない。
  run refusesOutsidePolicyTest =
    assert(locate(exampleDirectory, "did:web:erin") == NotPermitted)

  /// Peers に載せても、Policy になければ送らない。
  run peersDoNotPermitTest =
    assert(locate({ ...exampleDirectory, policy: Set() }, "did:key:alice") == NotPermitted)

  run respondsTest = {
    pure val plain = { carriesToken: true, contentTypeIsJson: true }
    assert(and {
      respond(plain, Accepted("alice")).status == 200,
      respond({ ...plain, contentTypeIsJson: false }, Accepted("alice")).status == 415,
      respond(plain, Refused(Stale)).status == 401,
      respond(plain, Refused(Stale)).challenge == Some(BearerInvalidToken),
      respond({ ...plain, carriesToken: false }, Refused(Malformed)).challenge == Some(Bearer),
      respond(plain, Refused(Unavailable)).status == 503,
      respond({ ...plain, contentTypeIsJson: false }, Refused(BadSignature)).status == 401,
    })
  }

  run transportTest =
    assert(and {
      permitsTransport(SameHost, PlainHttp),
      not(permitsTransport(ClosedNetwork, PlainHttp)),
      permitsTransport(ClosedNetwork, EncryptedChannel),
      not(permitsTransport(Internet, EncryptedChannel)),
      permitsTransport(Internet, Https),
    })

  pure val exampleVerifier: Verifier = {
    self: "carol",
    policy: Set("alice"),
    supported: Set("alice", "mallory"),
    resolvable: Set("alice", "mallory"),
    maximumLifetime: 5,
    clockSkew: 0,
    version: PROTOCOL_VERSION,
  }

  pure val exampleToken: Token = honestToken("alice", "carol", 10, 1, PROTOCOL_VERSION)

  run unsupportedVersionTest =
    assert(verify(exampleVerifier, 10, { ...exampleToken, version: PROTOCOL_VERSION + 1 }) == Refused(Unsupported))


  run acceptsHonestTokenTest =
    assert(verify(exampleVerifier, 10, exampleToken) == Accepted("alice"))

  /// 他人の DID を名乗っても、その DID の鍵で署名していなければ通らない。
  run refusesBorrowedIdentityTest =
    assert(verify(exampleVerifier, 10, { ...exampleToken, signer: "mallory" }) == Refused(BadSignature))

  /// Policy にない DID は、文書を解決する前に拒否する。
  run refusesOutsidePolicyBeforeResolvingTest =
    assert(verify({ ...exampleVerifier, resolvable: Set() }, 10, honestToken("mallory", "carol", 10, 1, PROTOCOL_VERSION))
      == Refused(Unsupported))

  run refusesOtherAudienceTest =
    assert(verify(exampleVerifier, 10, { ...exampleToken, audience: "dave" }) == Refused(Misdirected))

  run refusesExpiredTest =
    assert(verify(exampleVerifier, 12, exampleToken) == Refused(Stale))

  run refusesOverlongLifetimeTest =
    assert(verify(exampleVerifier, 10, { ...exampleToken, expiresAt: 16 }) == Refused(Stale))

  run reportsUnresolvableAsUnavailableTest =
    assert(verify({ ...exampleVerifier, resolvable: Set() }, 10, exampleToken) == Refused(Unavailable))
}
