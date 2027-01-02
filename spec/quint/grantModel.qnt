// -*- mode: Bluespec; -*-
/// 同じ sink の権利を持つ二人が、互いに独立して 7 番を委譲する。
/// 提供者の grant 表について、再送・番号の衝突・失効後の再登録を検査する。
module grantModel {
  import common.* from "./common"
  import lifetime.* from "./lifetime"
  import resource.* from "./resource"

  const KEEP_GRANTOR: bool
  const KEEP_BINDING: bool
  const KEEP_REVOKED: bool

  pure val secondRoot = issue(exampleRoot.issuer, exampleSink, "carol")
  pure val fromBob = grantUri(exampleSink, "bob", 7)
  pure val fromCarol = grantUri(exampleSink, "carol", 7)

  var provider: Issuer
  var registrationCorrect: bool
  var conflict: bool
  var replay: bool
  var replayAfterRevoke: bool

  action init = all {
    provider' = secondRoot.issuer,
    registrationCorrect' = true,
    conflict' = false,
    replay' = false,
    replayAfterRevoke' = false,
  }

  action register = {
    nondet byBob = oneOf(Set(true, false))
    nondet holder = oneOf(Set("dave", "eve"))
    val source = if (byBob) exampleRoot.uri else secondRoot.uri
    val expected = if (byBob) fromBob else fromCarol
    val other = if (byBob) fromCarol else fromBob
    val previous = provider.grants.lookup(expected.key)
    val changed = match previous { | None => false | Some(row) => row.holder != holder }
    val revoked = match previous { | None => false | Some(row) => row.revoked }
    // 対照では番号だけで検索する、相手の変更を許す、または失効した行を忘れる。
    val before =
      if (not(KEEP_GRANTOR) and provider.grants.has(other.key))
        { ...provider, grants: provider.grants.put(expected.key, provider.grants.get(other.key)) }
      else if ((not(KEEP_BINDING) and changed) or (not(KEEP_REVOKED) and revoked))
        { ...provider, grants: provider.grants.without(expected.key) }
      else provider
    val result = derive(before, expected.key.grantor, { grant: source, holder: holder, grantId: 7 })
    val correct =
      if (changed) result.failure == Some(GRANT_ID_REUSED) and result.issuer == provider
      else if (provider.closedGrants.contains(expected.key))
        result.failure == Some(ALREADY_CLOSED) and result.issuer == provider
      else if (revoked) result.failure == Some(REVOKED) and result.issuer == provider
      else result.failure == None and
        (if (previous == None) check(result.issuer, expected, holder) == Passed(exampleSink)
         else result.issuer == provider)
    all {
      provider' = result.issuer,
      registrationCorrect' = (registrationCorrect and correct),
      conflict' = changed,
      replay' = (previous != None and not(changed)),
      replayAfterRevoke' = (revoked and not(changed)),
    }
  }

  action withdraw = {
    nondet uri = oneOf(Set(fromBob, fromCarol))
    val result = revoke(provider, uri, uri.key.grantor)
    all {
      provider' = result.issuer,
      registrationCorrect' = (registrationCorrect and
        (not(provider.grants.has(uri.key)) or not(isLive(result.issuer, uri.key)))),
      conflict' = false, replay' = false, replayAfterRevoke' = false,
    }
  }

  action step = any { register, withdraw }
  val registrationSafe = registrationCorrect and provider.clock.now == 0 and provider.next < SUFFIX_SPACE and 7 < SUFFIX_SPACE
  val sameNumber = provider.grants.has(fromBob.key) and provider.grants.has(fromCarol.key)
  val oneRevoked = sameNumber and (isLive(provider, fromBob.key) != isLive(provider, fromCarol.key))
}

module grantSound {
  import grantModel(KEEP_GRANTOR = true, KEEP_BINDING = true, KEEP_REVOKED = true).* from "./grantModel"
}
module grantWithoutGrantor {
  import grantModel(KEEP_GRANTOR = false, KEEP_BINDING = true, KEEP_REVOKED = true).* from "./grantModel"
}
module grantWithoutBinding {
  import grantModel(KEEP_GRANTOR = true, KEEP_BINDING = false, KEEP_REVOKED = true).* from "./grantModel"
}
module grantWithoutRevocations {
  import grantModel(KEEP_GRANTOR = true, KEEP_BINDING = true, KEEP_REVOKED = false).* from "./grantModel"
}
