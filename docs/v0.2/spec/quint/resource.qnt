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
    // derive を頼んだ側が付けた名前。同じ名前の derive は、同じ grant を返す。
    label: Option[int],
    revoked: bool,
  }

  /// 招待トークン。最初の grant（root grant）を得る手段の一つである。
  type Invitation = {
    target: Resource,
    expiresAt: int,
    // 引き換えた相手と、そのとき作った grant。
    redeemed: Option[{ by: Did, grant: int }],
  }

  type Issuer = { self: Did, grants: int -> Grant, invitations: str -> Invitation, next: int }

  pure def emptyIssuer(self: Did): Issuer = { self: self, grants: Map(), invitations: Map(), next: 1 }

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
      grants: issuer.grants.put(issuer.next, {
        holder: holder, target: target, derivedFrom: None, ancestors: Set(), label: None, revoked: false,
      }),
      next: issuer.next + 1,
    },
    uri: { resource: target, grant: issuer.next },
  }

  type Derivation = Derived(List[GrantUri]) | DeriveDenied(int)

  /// grant/derive。一つでも通らなければ、grant を一つも作らない。
  ///
  /// derive は冪等である。頼む側は項目ごとに label を付け、issuer は、同じ (元の grant, holder, label) の
  /// 項目には、前に作った grant を返す。頼む側は、label を使い回さない。
  /// これにより、頼む側は応答を受け取るまで送り続けてよく、応答を失っても grant が宙に浮かない。
  pure def derive(issuer: Issuer, sender: Did, items: List[{ grant: GrantUri, holder: Did, label: int }], remembersLabels: bool): { issuer: Issuer, derivation: Derivation } = {
    pure val attempt = items.foldl({ issuer: issuer, uris: [], failure: None }, (state, wanted) =>
      match state.failure {
        | Some(_) => state
        | None =>
            match check(state.issuer, wanted.grant, sender) {
              | Denied(code) => { ...state, failure: Some(code) }
              | Passed(target) => {
                  pure val source = state.issuer.grants.get(wanted.grant.grant)
                  pure val made = state.issuer.grants.keys().filter(each => {
                    pure val candidate = state.issuer.grants.get(each)
                    and {
                      remembersLabels,
                      candidate.derivedFrom == Some(wanted.grant.grant),
                      candidate.holder == wanted.holder,
                      candidate.label == Some(wanted.label),
                    }
                  })
                  if (made != Set())
                    { ...state, uris: state.uris.concat(made.fold([], (uris, each) => uris.append({ resource: target, grant: each }))) }
                  else {
                    issuer: {
                      ...state.issuer,
                      grants: state.issuer.grants.put(state.issuer.next, {
                        holder: wanted.holder,
                        target: target,
                        derivedFrom: Some(wanted.grant.grant),
                        ancestors: source.ancestors.union(Set(wanted.grant.grant)),
                        label: Some(wanted.label),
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

  /// grant/revoke。送信者は、真の祖先の holder でなければならない。すでに失効していても成功とする（冪等）。
  pure def revoke(issuer: Issuer, uri: GrantUri, sender: Did): { issuer: Issuer, failure: Option[int] } =
    if (uri.resource.issuer != issuer.self or not(issuer.grants.has(uri.grant)))
      { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
    else if (issuer.grants.get(uri.grant).target != uri.resource)
      { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
    else if (issuer.grants.get(uri.grant).ancestors.exists(each => issuer.grants.get(each).holder == sender))
      { issuer: revokeLocally(issuer, uri.grant), failure: None }
    else { issuer: issuer, failure: Some(UNAUTHORIZED) }

  type Redemption = Redeemed(GrantUri) | RedeemDenied(int)

  /// grant/redeem。招待トークンを、送信者を holder とする grant に引き換える。
  ///
  /// redeem は冪等である。同じ送信者が同じトークンをもう一度出したら、前に作った grant を返す。
  /// トークンが存在しない・期限切れ・ほかの相手が引き換え済みのときは、区別せずに 1101 を返す。
  pure def redeem(issuer: Issuer, sender: Did, token: str, now: int): { issuer: Issuer, redemption: Redemption } =
    match issuer.invitations.lookup(token) {
      | None => { issuer: issuer, redemption: RedeemDenied(UNKNOWN_GRANT) }
      | Some(invitation) =>
          match invitation.redeemed {
            | Some(record) =>
                if (record.by == sender) { issuer: issuer, redemption: Redeemed({ resource: invitation.target, grant: record.grant }) }
                else { issuer: issuer, redemption: RedeemDenied(UNKNOWN_GRANT) }
            | None =>
                if (now > invitation.expiresAt) { issuer: issuer, redemption: RedeemDenied(UNKNOWN_GRANT) }
                else {
                  pure val issued = issue(issuer, invitation.target, sender)
                  {
                    issuer: {
                      ...issued.issuer,
                      invitations: issued.issuer.invitations.set(token, {
                        ...invitation,
                        redeemed: Some({ by: sender, grant: issued.uri.grant }),
                      }),
                    },
                    redemption: Redeemed(issued.uri),
                  }
                }
          }
    }

  // ---- 検査 ----

  pure val exampleSink: Resource = { issuer: "alice", kind: "sink", name: "events" }
  pure val exampleRoot = issue(emptyIssuer("alice"), exampleSink, "bob")

  run holderMayUseTest =
    assert(check(exampleRoot.issuer, exampleRoot.uri, "bob") == Passed(exampleSink))

  run othersMayNotUseTest =
    assert(check(exampleRoot.issuer, exampleRoot.uri, "carol") == Denied(UNAUTHORIZED))

  run revocationReachesDescendantsTest = {
    pure val first = derive(exampleRoot.issuer, "bob", [{ grant: exampleRoot.uri, holder: "carol", label: 1 }], true)
    pure val carolUri = { resource: exampleSink, grant: 2 }
    pure val second = derive(first.issuer, "carol", [{ grant: carolUri, holder: "dave", label: 1 }], true)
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
    pure val first = derive(exampleRoot.issuer, "bob", [{ grant: exampleRoot.uri, holder: "carol", label: 1 }], true)
    pure val carolUri = { resource: exampleSink, grant: 2 }
    assert(and {
      revoke(first.issuer, carolUri, "carol").failure == Some(UNAUTHORIZED),
      revoke(first.issuer, exampleRoot.uri, "carol").failure == Some(UNAUTHORIZED),
      revoke(first.issuer, exampleRoot.uri, "bob").failure == Some(UNAUTHORIZED),
    })
  }

  run deriveIsAllOrNothingTest = {
    pure val attempt = derive(exampleRoot.issuer, "bob", [
      { grant: exampleRoot.uri, holder: "carol", label: 1 },
      { grant: { resource: exampleSink, grant: 9 }, holder: "carol", label: 2 },
    ], true)
    assert(attempt.derivation == DeriveDenied(UNKNOWN_GRANT) and attempt.issuer == exampleRoot.issuer)
  }

  /// 同じ label の derive は同じ grant を返し、label が違えば別の grant を作る。
  run deriveIsIdempotentTest = {
    pure val request = [{ grant: exampleRoot.uri, holder: "carol", label: 1 }]
    pure val first = derive(exampleRoot.issuer, "bob", request, true)
    pure val again = derive(first.issuer, "bob", request, true)
    pure val other = derive(first.issuer, "bob", [{ grant: exampleRoot.uri, holder: "carol", label: 2 }], true)
    assert(and {
      again.derivation == first.derivation,
      again.issuer == first.issuer,
      other.derivation == Derived([{ resource: exampleSink, grant: 3 }]),
    })
  }

  pure val exampleInviting: Issuer = {
    ...emptyIssuer("alice"),
    invitations: Map("secret" -> { target: exampleSink, expiresAt: 10, redeemed: None }),
  }

  run redeemTest = {
    pure val first = redeem(exampleInviting, "bob", "secret", 5)
    pure val grant = { resource: exampleSink, grant: 1 }
    assert(and {
      first.redemption == Redeemed(grant),
      check(first.issuer, grant, "bob") == Passed(exampleSink),
      redeem(first.issuer, "bob", "secret", 99).redemption == Redeemed(grant),
      redeem(first.issuer, "carol", "secret", 5).redemption == RedeemDenied(UNKNOWN_GRANT),
      redeem(exampleInviting, "bob", "secret", 11).redemption == RedeemDenied(UNKNOWN_GRANT),
      redeem(exampleInviting, "bob", "guess", 5).redemption == RedeemDenied(UNKNOWN_GRANT),
    })
  }
}
