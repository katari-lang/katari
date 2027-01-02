// -*- mode: Bluespec; -*-
/// 同じ提供者で委譲と起動を繰り返す。履歴は検査専用で、受信側は参照できない。
module lifetimeModel {
  import common.* from "./common"
  import lifetime.* from "./lifetime"
  import resource.* from "./resource"
  import component.* from "./component"
  import scenarios.* from "./scenarios"

  const KEEP_FLOOR: bool
  const REMEMBER_GRANT: bool
  const REMEMBER_INSTANCE: bool
  const CHECK_AGE: bool
  pure val authority = rootOf("b")
  pure val registration = { grant: authority, holder: "c", grantId: 1 }
  pure val loan = derivedUri("a", registration)
  pure val delegated = { grant: loan, holder: "a", grantId: freshId({ now: 1, floorTime: 0 }, 1) }
  pure val nested = derivedUri("c", delegated)
  var host: Endpoint
  var grantEnded: bool
  var instanceEnded: bool
  var attemptedOld: bool
  var sawCascade: bool
  var rolledBack: bool

  action init = all {
    host' = initial.get("b"), grantEnded' = false, instanceEnded' = false,
    attemptedOld' = false, sawCascade' = false, rolledBack' = false,
  }

  action request = {
    nondet operation = oneOf(Set(1, 2, 3))
    val clock = host.issuer.clock
    val before = if (CHECK_AGE) host else
      { ...host, issuer: { ...host.issuer, clock: { ...clock, floorTime: 0 } } }
    val changed =
      if (operation == 1) handleDerive(before, "a", registration).endpoint
      else if (operation == 2) handleInit(before, "a", authority, 1, Set(), true).endpoint
      else handleDerive(before, "c", delegated).endpoint
    all {
      host' = { ...changed, issuer: { ...changed.issuer, clock: clock } },
      attemptedOld' = (attemptedOld or (clock.floorTime > 0 and
        ((operation == 1 and grantEnded) or (operation == 2 and instanceEnded)))),
      grantEnded' = grantEnded, instanceEnded' = instanceEnded, sawCascade' = sawCascade, rolledBack' = rolledBack,
    }
  }

  action closeGrant = {
    val nextHost = handleRevoke(host, "a", loan).endpoint
    all {
      host' = if (REMEMBER_GRANT) nextHost else { ...nextHost, issuer: { ...nextHost.issuer, closedGrants: Set() } },
      grantEnded' = true, instanceEnded' = instanceEnded,
      sawCascade' = (sawCascade or isLive(host.issuer, nested.key)),
      attemptedOld' = attemptedOld, rolledBack' = rolledBack,
    }
  }

  action closeInstance = {
    val stopped = handleDispose(host, "a", 1).endpoint
    val ended = if (stopped.hosted.has(x)) finishDispose(commitDispose(stopped, x), x) else stopped
    all {
      host' = if (REMEMBER_INSTANCE) ended else { ...ended, closedInstances: Set() },
      instanceEnded' = true, grantEnded' = grantEnded,
      attemptedOld' = attemptedOld, sawCascade' = sawCascade, rolledBack' = rolledBack,
    }
  }

  action tick = {
    nondet now = oneOf(Set(0, 1, WINDOW_MILLIS, WINDOW_MILLIS + 1, WINDOW_MILLIS + 2))
    val updated = collect(host, now)
    val clock = advance(initialClock, now)
    all {
      host' = if (KEEP_FLOOR) updated else { ...updated, issuer: { ...updated.issuer, clock: clock } },
      rolledBack' = (rolledBack or now < host.issuer.clock.now),
      grantEnded' = grantEnded, instanceEnded' = instanceEnded, attemptedOld' = attemptedOld, sawCascade' = sawCascade,
    }
  }

  action step = any { request, request, closeGrant, closeInstance, tick }
  val oldButLive = host.issuer.clock.floorTime > 0 and
    (isLive(host.issuer, loan.key) or host.hosted.has(x))
  val forgotten = grantEnded and instanceEnded and host.issuer.closedGrants == Set()
    and host.closedInstances == Set() and not(host.issuer.grants.has(loan.key))
  val safety = and {
    not(grantEnded) or (not(isLive(host.issuer, loan.key)) and not(isLive(host.issuer, nested.key))),
    not(instanceEnded) or not(host.hosted.has(x)),
    host.issuer.grants.keys().forall(key => host.issuer.grants.get(key).ancestors.subseteq(host.issuer.grants.keys())),
    isLive(host.issuer, authority.key),
  }
}

module lifetimeSound {
  import lifetimeModel(KEEP_FLOOR = true, REMEMBER_GRANT = true, REMEMBER_INSTANCE = true, CHECK_AGE = true).* from "./lifetimeModel"
}

module lifetimeWithoutFloor {
  import lifetimeModel(KEEP_FLOOR = false, REMEMBER_GRANT = true, REMEMBER_INSTANCE = true, CHECK_AGE = true).* from "./lifetimeModel"
}

module lifetimeWithoutGrantMarker {
  import lifetimeModel(KEEP_FLOOR = true, REMEMBER_GRANT = false, REMEMBER_INSTANCE = true, CHECK_AGE = true).* from "./lifetimeModel"
}

module lifetimeWithoutInstanceMarker {
  import lifetimeModel(KEEP_FLOOR = true, REMEMBER_GRANT = true, REMEMBER_INSTANCE = false, CHECK_AGE = true).* from "./lifetimeModel"
}

module lifetimeWithoutAge {
  import lifetimeModel(KEEP_FLOOR = true, REMEMBER_GRANT = true, REMEMBER_INSTANCE = true, CHECK_AGE = false).* from "./lifetimeModel"
}
