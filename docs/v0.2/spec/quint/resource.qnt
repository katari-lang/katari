// -*- mode: Bluespec; -*-
/// リソース層。issuer が grant の表を持ち、使用のたびにその表だけで判断する。
///
/// 各エンドポイントはリソースを保持する。なるべく、あらゆる状態をリソースとして扱うことが望ましい。
/// 一部のリソースは貸し出せる。貸し出しは、grant を受け渡すことで行う。
/// URI の文字列としての形は ../schema/katari-protocol.schema.json が定める。
module resource {
  import common.* from "./common"
  import auth.* from "./auth"

  pure val NO_METHOD = -32601
  pure val INVALID_PARAMS = -32602
  pure val UNKNOWN_GRANT = 1101
  pure val UNAUTHORIZED = 1102
  pure val REVOKED = 1103

  /// katari:<issuer>/<kind>/<name>
  /// kind はリソースの種別である。この仕様が定める種別は component で、標準の種別は別に定める。
  /// URI は公開の識別子であり、権限ではない。権限の判断に用いてはならず、秘密の値を入れてはならない。
  type Resource = { issuer: Did, kind: str, name: str }

  /// <リソースの URI>/grant/<grant>
  type GrantUri = { resource: Resource, grant: int }

  type Grant = {
    holder: Did,
    target: Resource,
    derivedFrom: Option[int],
    // derivedFrom をたどって届く grant のすべて。
    ancestors: Set[int],
    revoked: bool,
  }

  type Issuer = { self: Did, grants: int -> Grant, next: int }

  /// grant と、その祖先のすべてが失効していない。
  pure def isLive(issuer: Issuer, grant: int): bool =
    if (issuer.grants.has(grant))
      Set(grant).union(issuer.grants.get(grant).ancestors).forall(each => not(issuer.grants.get(each).revoked))
    else false

  type Check = Passed(Resource) | Denied(int)

  /// grant を受け取るメソッドの検証。
  pure def check(issuer: Issuer, uri: GrantUri, sender: Did): Check =
    if (uri.resource.issuer != issuer.self) Denied(UNKNOWN_GRANT)
    else if (not(issuer.grants.has(uri.grant))) Denied(UNKNOWN_GRANT)
    else if (issuer.grants.get(uri.grant).target != uri.resource) Denied(UNKNOWN_GRANT)
    else if (issuer.grants.get(uri.grant).holder != sender) Denied(UNAUTHORIZED)
    else if (not(isLive(issuer, uri.grant))) Denied(REVOKED)
    else Passed(uri.resource)

  type Entry = Entered(Resource) | Barred(int)

  /// 種別のメソッドに共通の受理の手順。grant を検証し、メソッドが対象の種別のものであることと、
  /// params がデータである（参照を含まない）ことを確かめる。その後の検査は、種別が定める。
  /// 種別のメソッドは、データを受け取るか、持っている内容を返す短い操作とし、応答時間の上限の中で応答する。
  pure def enter(issuer: Issuer, sender: Did, uri: GrantUri, kind: str, carriesReference: bool): Entry =
    match check(issuer, uri, sender) {
      | Denied(code) => Barred(code)
      | Passed(target) =>
          if (target.kind != kind) Barred(NO_METHOD)
          else if (carriesReference) Barred(INVALID_PARAMS)
          else Entered(target)
    }

  /// 自分のリソースへの grant を作る。
  pure def issue(issuer: Issuer, target: Resource, holder: Did): { issuer: Issuer, uri: GrantUri } = {
    issuer: {
      ...issuer,
      grants: issuer.grants.put(issuer.next, { holder: holder, target: target, derivedFrom: None, ancestors: Set(), revoked: false }),
      next: issuer.next + 1,
    },
    uri: { resource: target, grant: issuer.next },
  }

  type Derivation = Derived(List[GrantUri]) | DeriveDenied(int)

  /// grant/derive。一つでも通らなければ、grant を一つも作らない。
  pure def derive(issuer: Issuer, sender: Did, items: List[{ grant: GrantUri, holder: Did }]): { issuer: Issuer, derivation: Derivation } = {
    pure val attempt = items.foldl({ issuer: issuer, uris: [], failure: None }, (state, wanted) =>
      match state.failure {
        | Some(_) => state
        | None =>
            match check(state.issuer, wanted.grant, sender) {
              | Denied(code) => { ...state, failure: Some(code) }
              | Passed(target) => {
                  pure val source = state.issuer.grants.get(wanted.grant.grant)
                  {
                    issuer: {
                      ...state.issuer,
                      grants: state.issuer.grants.put(state.issuer.next, {
                        holder: wanted.holder,
                        target: target,
                        derivedFrom: Some(wanted.grant.grant),
                        ancestors: source.ancestors.union(Set(wanted.grant.grant)),
                        revoked: false,
                      }),
                      next: state.issuer.next + 1,
                    },
                    uris: state.uris.append({ resource: target, grant: state.issuer.next }),
                    failure: None,
                  }
                }
            }
      })
    match attempt.failure {
      | Some(code) => { issuer: issuer, derivation: DeriveDenied(code) }
      | None => { issuer: attempt.issuer, derivation: Derived(attempt.uris) }
    }
  }

  /// issuer 自身による失効。sub-grant は isLive によって同時に失効する。
  pure def revokeLocally(issuer: Issuer, grant: int): Issuer =
    if (issuer.grants.has(grant))
      { ...issuer, grants: issuer.grants.set(grant, { ...issuer.grants.get(grant), revoked: true }) }
    else issuer

  /// grant/revoke。送信者は、真の祖先の holder でなければならない。
  pure def revoke(issuer: Issuer, uri: GrantUri, sender: Did): { issuer: Issuer, failure: Option[int] } =
    if (uri.resource.issuer != issuer.self or not(issuer.grants.has(uri.grant)))
      { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
    else if (issuer.grants.get(uri.grant).target != uri.resource)
      { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
    else if (issuer.grants.get(uri.grant).ancestors.exists(each => issuer.grants.get(each).holder == sender))
      { issuer: revokeLocally(issuer, uri.grant), failure: None }
    else { issuer: issuer, failure: Some(UNAUTHORIZED) }

  // ---- 検査 ----

  pure val exampleSink: Resource = { issuer: "alice", kind: "sink", name: "events" }
  pure val exampleRoot = issue({ self: "alice", grants: Map(), next: 1 }, exampleSink, "bob")

  run holderMayUseTest =
    assert(check(exampleRoot.issuer, exampleRoot.uri, "bob") == Passed(exampleSink))

  run othersMayNotUseTest =
    assert(check(exampleRoot.issuer, exampleRoot.uri, "carol") == Denied(UNAUTHORIZED))

  run revocationReachesDescendantsTest = {
    pure val first = derive(exampleRoot.issuer, "bob", [{ grant: exampleRoot.uri, holder: "carol" }])
    pure val carolUri = { resource: exampleSink, grant: 2 }
    pure val second = derive(first.issuer, "carol", [{ grant: carolUri, holder: "dave" }])
    pure val daveUri = { resource: exampleSink, grant: 3 }
    pure val revoked = revoke(second.issuer, carolUri, "bob")
    assert(and {
      first.derivation == Derived([carolUri]),
      second.derivation == Derived([daveUri]),
      check(second.issuer, daveUri, "dave") == Passed(exampleSink),
      revoked.failure == None,
      check(revoked.issuer, carolUri, "carol") == Denied(REVOKED),
      check(revoked.issuer, daveUri, "dave") == Denied(REVOKED),
      check(revoked.issuer, exampleRoot.uri, "bob") == Passed(exampleSink),
    })
  }

  /// holder は自分の grant を失効させられず、子孫の holder は祖先を失効させられない。
  run onlyAncestorsRevokeTest = {
    pure val first = derive(exampleRoot.issuer, "bob", [{ grant: exampleRoot.uri, holder: "carol" }])
    pure val carolUri = { resource: exampleSink, grant: 2 }
    assert(and {
      revoke(first.issuer, carolUri, "carol").failure == Some(UNAUTHORIZED),
      revoke(first.issuer, exampleRoot.uri, "carol").failure == Some(UNAUTHORIZED),
      revoke(first.issuer, exampleRoot.uri, "bob").failure == Some(UNAUTHORIZED),
    })
  }

  run deriveIsAllOrNothingTest = {
    pure val attempt = derive(exampleRoot.issuer, "bob", [
      { grant: exampleRoot.uri, holder: "carol" },
      { grant: { resource: exampleSink, grant: 9 }, holder: "carol" },
    ])
    assert(attempt.derivation == DeriveDenied(UNKNOWN_GRANT) and attempt.issuer == exampleRoot.issuer)
  }
}
