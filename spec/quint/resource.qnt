// -*- mode: Bluespec; -*-
/// リソース層。issuer が grant の表を持ち、使用のたびにその表だけで判断する。
///
/// 各エンドポイントはリソースを保持する。なるべく、あらゆる状態をリソースとして扱うことが望ましい。
/// 一部のリソースは貸し出せる。貸し出しは、grant を受け渡すことで行う。
/// URI の文字列としての形は ../schema/katari-protocol.schema.json が定める。
module resource {
  import common.* from "./common"
  import auth.* from "./auth"
  import lifetime.* from "./lifetime"

  pure val NO_METHOD = -32601
  pure val INVALID_PARAMS = -32602
  pure val UNKNOWN_GRANT = 1101
  pure val UNAUTHORIZED = 1102
  pure val REVOKED = 1103
  pure val GRANT_ID_REUSED = 1104

  /// katari:<issuer>/<kind>/<resourceId>。リソース ID は不透明な記号で表す。
  /// kind はリソースの種別である。この仕様が定める種別は component で、標準の種別は別に定める。
  /// URI は公開の識別子であり、権限ではない。権限の判断に用いてはならず、秘密の値を入れてはならない。
  type Resource = { issuer: Did, kind: str, resourceId: str }

  /// <リソースの URI>/grant/<grantor の DID>/<grantId>
  /// issuer が宛先を、grantor が番号の名前空間を決める。
  type GrantKey = { grantor: Did, grantId: int }
  type GrantUri = { resource: Resource, key: GrantKey }
  type DeriveRequest = { grant: GrantUri, holder: Did, grantId: int }

  pure def grantUri(target: Resource, grantor: Did, grantId: int): GrantUri =
    { resource: target, key: { grantor: grantor, grantId: grantId } }

  pure def derivedUri(sender: Did, request: DeriveRequest): GrantUri =
    grantUri(request.grant.resource, sender, request.grantId)

  type Grant = {
    holder: Did,
    target: Resource,
    derivedFrom: Option[GrantKey],
    // derivedFrom をたどって届く grant のすべて。
    ancestors: Set[GrantKey],
    revoked: bool,
  }

  /// 招待トークン。最初の grant（root grant）を得る手段の一つである。
  type Invitation = {
    target: Resource,
    expiresAt: int,
    // 引き換えた相手と、そのとき作った grant。
    redeemed: Option[{ by: Did, grant: GrantKey }],
  }

  type Issuer = {
    self: Did, grants: GrantKey -> Grant, invitations: str -> Invitation, next: int,
    clock: Clock, closedGrants: Set[GrantKey],
  }

  pure def emptyIssuer(self: Did): Issuer = { self: self, grants: Map(), invitations: Map(), next: 1, clock: initialClock, closedGrants: Set() }

  /// grant と、その祖先のすべてが失効していない。
  pure def isLive(issuer: Issuer, grant: GrantKey): bool =
    if (issuer.grants.has(grant))
      Set(grant).union(issuer.grants.get(grant).ancestors).forall(each => not(issuer.grants.get(each).revoked))
    else false

  /// 時計の下限と失効記録を一緒に確定する。祖先がなくなる前に子孫の失効も確定する。
  pure def collectGrants(issuer: Issuer, now: int): Issuer = {
    pure val clock = advance(issuer.clock, now)
    pure val dead = issuer.grants.keys().filter(key => not(isLive(issuer, key)))
    pure val retained = issuer.grants.keys().exclude(dead)
    pure val invitations = issuer.invitations.keys().filter(token => issuer.invitations.get(token).expiresAt >= now)
    {
      ...issuer, clock: clock,
      closedGrants: issuer.closedGrants.union(dead).filter(key => not(expired(clock, key.grantId))),
      grants: retained.mapBy(key => issuer.grants.get(key)),
      invitations: invitations.mapBy(token => issuer.invitations.get(token)),
    }
  }

  type Check = Passed(Resource) | Denied(int)

  /// grant を受け取るメソッドの検証。
  pure def check(issuer: Issuer, uri: GrantUri, sender: Did): Check =
    if (uri.resource.issuer != issuer.self) Denied(UNKNOWN_GRANT)
    else if (not(issuer.grants.has(uri.key))) Denied(UNKNOWN_GRANT)
    else if (issuer.grants.get(uri.key).target != uri.resource) Denied(UNKNOWN_GRANT)
    else if (issuer.grants.get(uri.key).holder != sender) Denied(UNAUTHORIZED)
    else if (not(isLive(issuer, uri.key))) Denied(REVOKED)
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

  /// 自分のリソース、招待、他者への derive で一つの採番元を使う。未登録のまま閉じても番号は戻さない。
  pure def reserveGrant(issuer: Issuer, target: Resource): { issuer: Issuer, uri: GrantUri } = {
    issuer: { ...issuer, next: issuer.next + 1 },
    uri: grantUri(target, issuer.self, freshId(issuer.clock, issuer.next)),
  }

  /// root grant は提供者自身が採番し、その場で登録する。
  pure def issue(issuer: Issuer, target: Resource, holder: Did): { issuer: Issuer, uri: GrantUri } = {
    pure val reserved = reserveGrant(issuer, target)
    {
      ...reserved,
      issuer: {
        ...reserved.issuer,
        grants: issuer.grants.put(reserved.uri.key, {
          holder: holder, target: target, derivedFrom: None, ancestors: Set(), revoked: false,
        }),
      },
    }
  }

  /// 一件ごとに確認し、再送と取り消しも同じキー単位で行う。URI は依頼側で既知。
  pure def derive(issuer: Issuer, sender: Did, request: DeriveRequest): { issuer: Issuer, failure: Option[int] } = {
    pure def reject(code: int): { issuer: Issuer, failure: Option[int] } = { issuer: issuer, failure: Some(code) }
    match check(issuer, request.grant, sender) {
      | Denied(code) => reject(code)
      | Passed(target) => {
          pure val parent = request.grant.key
          pure val key = derivedUri(sender, request).key
          match issuer.grants.lookup(key) {
            | Some(existing) =>
                if (existing.derivedFrom != Some(parent) or existing.holder != request.holder or existing.target != target)
                  reject(GRANT_ID_REUSED)
                else if (not(isLive(issuer, key))) reject(REVOKED)
                else { issuer: issuer, failure: None }
            | None => match creationError(issuer.clock, key.grantId, issuer.closedGrants.contains(key)) {
                | Some(code) => reject(code)
                | None => {
                    issuer: {
                      ...issuer,
                      grants: issuer.grants.put(key, {
                        holder: request.holder, target: target, derivedFrom: Some(parent),
                        ancestors: issuer.grants.get(parent).ancestors.union(Set(parent)), revoked: false,
                      }),
                    },
                    failure: None,
                  }
              }
          }
        }
    }
  }

  /// issuer 自身による失効。sub-grant は isLive によって同時に失効する。
  pure def revokeLocally(issuer: Issuer, grant: GrantKey): Issuer =
    if (issuer.grants.has(grant))
      { ...issuer, grants: issuer.grants.set(grant, { ...issuer.grants.get(grant), revoked: true }) }
    else issuer

  /// grant/revoke。提供者自身または真の祖先の holder が失効させる。すでに失効していても成功とする（冪等）。
  pure def revoke(issuer: Issuer, uri: GrantUri, sender: Did): { issuer: Issuer, failure: Option[int] } =
    if (uri.resource.issuer != issuer.self) { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
    else if (not(issuer.grants.has(uri.key))) {
      // 登録前に自分が採番したものだけを閉じられる。未登録の祖先関係は推測しない。
      if (sender != uri.key.grantor) { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
      else if (issuer.closedGrants.contains(uri.key)) { issuer: issuer, failure: None }
      else if (ahead(issuer.clock, uri.key.grantId)) { issuer: issuer, failure: Some(CLOCK_AHEAD) }
      else {
        issuer: { ...issuer, closedGrants: remember(issuer.clock, uri.key.grantId, issuer.closedGrants, uri.key) },
        failure: None,
      }
    }
    else if (issuer.grants.get(uri.key).target != uri.resource)
      { issuer: issuer, failure: Some(UNKNOWN_GRANT) }
    else if (issuer.self == sender or issuer.grants.get(uri.key).ancestors.exists(each => issuer.grants.get(each).holder == sender))
      { issuer: revokeLocally(issuer, uri.key), failure: None }
    else { issuer: issuer, failure: Some(UNAUTHORIZED) }

  type Redemption = Redeemed(GrantUri) | RedeemDenied(int)

  /// grant/redeem。招待トークンを、送信者を holder とする grant に引き換える。
  ///
  /// 招待と引き換え先の grant が有効な間だけ、同じ送信者への再送で既存の grant を返す。
  /// トークンが存在しない・期限切れ・ほかの相手が引き換え済みのときは、区別せずに 1101 を返す。
  pure def redeem(issuer: Issuer, sender: Did, token: str, now: int): { issuer: Issuer, redemption: Redemption } =
    match issuer.invitations.lookup(token) {
      | None => { issuer: issuer, redemption: RedeemDenied(UNKNOWN_GRANT) }
      | Some(invitation) =>
          if (now > invitation.expiresAt) { issuer: issuer, redemption: RedeemDenied(UNKNOWN_GRANT) }
          else match invitation.redeemed {
            | Some(record) =>
                if (record.by == sender and isLive(issuer, record.grant)) { issuer: issuer, redemption: Redeemed({ resource: invitation.target, key: record.grant }) }
                else { issuer: issuer, redemption: RedeemDenied(UNKNOWN_GRANT) }
            | None => {
                pure val issued = issue(issuer, invitation.target, sender)
                {
                  issuer: {
                    ...issued.issuer,
                    invitations: issued.issuer.invitations.set(token, {
                      ...invitation,
                      redeemed: Some({ by: sender, grant: issued.uri.key }),
                    }),
                  },
                  redemption: Redeemed(issued.uri),
                }
              }
          }
    }

  // ---- 検査 ----

  pure val exampleSink: Resource = { issuer: "alice", kind: "sink", resourceId: "events" }
  pure val exampleRoot = issue(emptyIssuer("alice"), exampleSink, "bob")

  run holderMayUseTest =
    assert(check(exampleRoot.issuer, exampleRoot.uri, "bob") == Passed(exampleSink))

  run othersMayNotUseTest =
    assert(check(exampleRoot.issuer, exampleRoot.uri, "carol") == Denied(UNAUTHORIZED))

  run revocationReachesDescendantsTest = {
    pure val first = derive(exampleRoot.issuer, "bob", { grant: exampleRoot.uri, holder: "carol", grantId: 1 })
    pure val carolUri = grantUri(exampleSink, "bob", 1)
    pure val second = derive(first.issuer, "carol", { grant: carolUri, holder: "dave", grantId: 1 })
    pure val daveUri = grantUri(exampleSink, "carol", 1)
    pure val revoked = revoke(second.issuer, carolUri, "bob")
    assert(and {
      first.failure == None,
      second.failure == None,
      check(second.issuer, daveUri, "dave") == Passed(exampleSink),
      revoked.failure == None,
      check(revoked.issuer, carolUri, "carol") == Denied(REVOKED),
      check(revoked.issuer, daveUri, "dave") == Denied(REVOKED),
      check(revoked.issuer, exampleRoot.uri, "bob") == Passed(exampleSink),
    })
  }

  /// 提供者自身と真の祖先の holder だけが失効させられる。
  run providerOrAncestorRevokesTest = {
    pure val first = derive(exampleRoot.issuer, "bob", { grant: exampleRoot.uri, holder: "carol", grantId: 1 })
    pure val carolUri = grantUri(exampleSink, "bob", 1)
    assert(and {
      revoke(first.issuer, carolUri, "alice").failure == None,
      revoke(first.issuer, carolUri, "carol").failure == Some(UNAUTHORIZED),
      revoke(first.issuer, exampleRoot.uri, "carol").failure == Some(UNAUTHORIZED),
      revoke(first.issuer, exampleRoot.uri, "bob").failure == Some(UNAUTHORIZED),
    })
  }

  /// 同じリソースに二人が同じ番号を振れる。片方の失効はもう片方に及ばない。
  run differentGrantorsTest = {
    pure val root = issue(exampleRoot.issuer, exampleSink, "carol")
    pure val first = derive(root.issuer, "bob", { grant: exampleRoot.uri, holder: "dave", grantId: 1 })
    pure val second = derive(first.issuer, "carol", { grant: root.uri, holder: "dave", grantId: 1 })
    pure val fromBob = grantUri(exampleSink, "bob", 1)
    pure val fromCarol = grantUri(exampleSink, "carol", 1)
    pure val revoked = revoke(second.issuer, fromBob, "bob")
    assert(and {
      first.failure == None,
      second.failure == None,
      revoke(second.issuer, fromCarol, "bob").failure == Some(UNAUTHORIZED),
      check(revoked.issuer, fromBob, "dave") == Denied(REVOKED),
      check(revoked.issuer, fromCarol, "dave") == Passed(exampleSink),
      check(revoked.issuer, fromCarol, "bob") == Denied(UNAUTHORIZED),
    })
  }

  run grantIdConflictTest = {
    pure val root = issue(exampleRoot.issuer, exampleSink, "bob")
    pure val request = { grant: exampleRoot.uri, holder: "carol", grantId: 7 }
    pure val first = derive(root.issuer, "bob", request)
    pure val rebind = derive(first.issuer, "bob", { ...request, grant: root.uri })
    pure val other = issue(first.issuer, { ...exampleSink, resourceId: "other" }, "bob")
    pure val retarget = derive(other.issuer, "bob", { ...request, grant: other.uri })
    pure val changedHolder = derive(first.issuer, "bob", { ...request, holder: "dave" })
    assert(and {
      rebind.failure == Some(GRANT_ID_REUSED),
      rebind.issuer == first.issuer,
      retarget.failure == Some(GRANT_ID_REUSED),
      retarget.issuer == other.issuer,
      changedHolder.failure == Some(GRANT_ID_REUSED),
      changedHolder.issuer == first.issuer,
      derive(root.issuer, "carol", request).failure == Some(UNAUTHORIZED),
    })
  }

  /// 一方の派生元が失効しても、別の登録は同じキーで照合できる。
  run independentDerivationsTest = {
    pure val other = issue(exampleRoot.issuer, exampleSink, "bob")
    pure val left = { grant: exampleRoot.uri, holder: "carol", grantId: 1 }
    pure val right = { grant: other.uri, holder: "carol", grantId: 2 }
    pure val first = derive(other.issuer, "bob", left)
    pure val both = derive(first.issuer, "bob", right)
    pure val later = collectGrants(revokeLocally(both.issuer, exampleRoot.uri.key), 8 * WINDOW_MILLIS)
    pure val retried = derive(later, "bob", right)
    assert(and {
      first.failure == None, both.failure == None,
      derive(later, "bob", left).failure == Some(UNKNOWN_GRANT),
      retried.failure == None, retried.issuer == later,
      check(later, derivedUri("bob", right), "carol") == Passed(exampleSink),
    })
  }

  /// 同じ元の grant と holder でも、貸し出しを区別する。再送では増やさない。
  run deriveIsIdempotentTest = {
    pure val request = { grant: exampleRoot.uri, holder: "carol", grantId: 1 }
    pure val first = derive(exampleRoot.issuer, "bob", request)
    pure val again = derive(first.issuer, "bob", request)
    pure val other = derive(first.issuer, "bob", { grant: exampleRoot.uri, holder: "carol", grantId: 2 })
    assert(and {
      first.failure == None, again.failure == None,
      again.issuer == first.issuer,
      other.failure == None, check(other.issuer, grantUri(exampleSink, "bob", 2), "carol") == Passed(exampleSink),
    })
  }

  /// instanceId だけを使うと、貸し直しも前の derive の再送と区別できず、失効済みのキーとして拒否される。
  run deriveAfterRevokeTest = {
    pure val derivationRequest = { grant: exampleRoot.uri, holder: "carol", grantId: 1 }
    pure val first = derive(exampleRoot.issuer, "bob", derivationRequest)
    pure val oldGrant = grantUri(exampleSink, "bob", 1)
    pure val closed = revoke(first.issuer, oldGrant, "bob").issuer
    pure val replay = derive(closed, "bob", derivationRequest)
    pure val fresh = derive(closed, "bob", { ...derivationRequest, grantId: 2 })
    pure val newGrant = grantUri(exampleSink, "bob", 2)
    assert(and {
      replay.failure == Some(REVOKED),
      check(replay.issuer, oldGrant, "carol") == Denied(REVOKED),
      fresh.failure == None,
      check(fresh.issuer, newGrant, "carol") == Passed(exampleSink),
      check(fresh.issuer, oldGrant, "carol") == Denied(REVOKED),
    })
  }

  run closeBeforeRegistrationTest = {
    pure val uri = grantUri(exampleSink, "bob", 2)
    pure val closed = revoke(exampleRoot.issuer, uri, "bob")
    pure val registration = { grant: exampleRoot.uri, holder: "carol", grantId: 2 }
    pure val replay = derive(closed.issuer, "bob", registration)
    pure val later = collectGrants(closed.issuer, WINDOW_MILLIS + 1)
    assert(and {
      revoke(exampleRoot.issuer, uri, "mallory").issuer == exampleRoot.issuer,
      closed.failure == None, replay.failure == Some(ALREADY_CLOSED),
      replay.issuer == closed.issuer, later.closedGrants == Set(),
      derive(later, "bob", registration).failure == Some(CREATION_EXPIRED),
      revoke(later, uri, "bob").failure == None,
    })
  }

  pure val exampleInviting: Issuer = {
    ...emptyIssuer("alice"),
    invitations: Map("secret" -> { target: exampleSink, expiresAt: 10, redeemed: None }),
  }

  run redeemTest = {
    pure val first = redeem(exampleInviting, "bob", "secret", 5)
    pure val grant = grantUri(exampleSink, "alice", 1)
    assert(and {
      first.redemption == Redeemed(grant),
      check(first.issuer, grant, "bob") == Passed(exampleSink),
      redeem(first.issuer, "bob", "secret", 6).redemption == Redeemed(grant),
      redeem(first.issuer, "bob", "secret", 99).redemption == RedeemDenied(UNKNOWN_GRANT),
      redeem(first.issuer, "carol", "secret", 5).redemption == RedeemDenied(UNKNOWN_GRANT),
      redeem(exampleInviting, "bob", "secret", 11).redemption == RedeemDenied(UNKNOWN_GRANT),
      redeem(exampleInviting, "bob", "guess", 5).redemption == RedeemDenied(UNKNOWN_GRANT),
    })
  }
}
