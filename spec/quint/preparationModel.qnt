// -*- mode: Bluespec; -*-
/// 起動済みの y を更新するために、x が自分の sink 引数を委譲する。
/// dispose と derive の登録・応答の順序、および同じ親の連続起動を検査する。
module preparationModel {
  import common.* from "./common"
  import lifetime.* from "./lifetime"
  import resource.* from "./resource"
  import component.* from "./component"
  import scenarios.* from "./scenarios"

  const CANCEL_UNUSED: bool
  const KEEP_SEQUENCE: bool

  pure val running = settle(xStarted.setBy("b", actor =>
    xComponent.fold(actor, (current, component) => start(current, Set(x), component, Set()))))
  pure val requestId = running.get("b").next
  pure val preparing = revise(running.get("b"), yInstanceId, xSink.map(grant => Borrowed(grant)))
  pure val request = preparing.outbox.get(requestId).message
  pure val reserved = preparing.started.get(yInstanceId).arguments.map(argument => argument.grant)

  var parent: Endpoint
  var provider: Endpoint
  var result: Option[Answer]
  var stopped: bool
  var answeredAfterStop: bool
  var sameTime: bool
  var correctTime: bool

  action init = all {
    parent' = preparing, provider' = running.get("a"), result' = None,
    stopped' = false, answeredAfterStop' = false, sameTime' = false, correctTime' = true,
  }

  action stop = all {
    not(stopped),
    // 対照では dispose を送っても未送信の引数を保持する。
    parent' = if (CANCEL_UNUSED) dispose(parent, yInstanceId)
      else flush({ ...parent, started: parent.started.setBy(yInstanceId, row =>
        { ...row, disposeRequested: true }) }, yInstanceId),
    stopped' = true, result' = result, provider' = provider,
    answeredAfterStop' = answeredAfterStop, sameTime' = sameTime, correctTime' = correctTime,
  }

  action register = {
    nondet now = oneOf(Set(0, WINDOW_MILLIS + 1))
    val handled = handle(collect(provider, now), "b", request, true)
    all {
      result == None,
      result' = Some(handled.answer), provider' = handled.endpoint,
      parent' = parent, stopped' = stopped, answeredAfterStop' = answeredAfterStop,
      sameTime' = sameTime, correctTime' = correctTime,
    }
  }

  action answer = all {
    stopped, result != None, not(answeredAfterStop),
    parent' = match result {
      | None => parent
      | Some(reply) => receiveAnswer(parent, requestId, reply)
    },
    answeredAfterStop' = true, result' = result, provider' = provider, stopped' = stopped,
    sameTime' = sameTime, correctTime' = correctTime,
  }

  action revokeUnused = {
    nondet id = oneOf(parent.outbox.keys().filter(index =>
      parent.outbox.get(index).delivery == Pending and
      (match parent.outbox.get(index).message { | Revoke(_) => true | _ => false })))
    val handled = handle(provider, "b", parent.outbox.get(id).message, true)
    all {
      provider' = handled.endpoint, parent' = receiveAnswer(parent, id, handled.answer),
      stopped' = stopped, result' = result, answeredAfterStop' = answeredAfterStop,
      sameTime' = sameTime, correctTime' = correctTime,
    }
  }

  action launchPair = {
    nondet firstTime = oneOf(Set(0, 60000, WINDOW_MILLIS))
    nondet elapsed = oneOf(Set(0, 1))
    val first = start(collect(initial.get("a"), firstTime), Set(), rootOf("b"), Set())
    // 対照では前回の ID に含まれる時刻を次の採番に持ち越す。
    val sequence = if (KEEP_SEQUENCE) first.next else first.next + firstTime * SUFFIX_SPACE
    val second = start(collect({ ...first, next: sequence }, firstTime + elapsed), Set(), rootOf("b"), Set())
    val added = second.started.keys().exclude(first.started.keys())
    all {
      sameTime' = (sameTime or (elapsed == 0 and firstTime > 0)),
      correctTime' = (correctTime and added.size() == 1 and added.forall(id => timestamp(id) == firstTime + elapsed)),
      parent' = parent, provider' = provider, result' = result, stopped' = stopped, answeredAfterStop' = answeredAfterStop,
    }
  }

  action step = any { stop, register, answer, revokeUnused, launchPair }
  val expiredReply = answeredAfterStop and result == Some(Declined(CREATION_EXPIRED))
  val successAfterStop = answeredAfterStop and result == Some(Done)
  val closedFirst = answeredAfterStop and result == Some(Declined(ALREADY_CLOSED))
  val safe = and {
    correctTime,
    parent.hosted.get(x).failure == None,
    not(stopped) or and {
      parent.outbox.get(requestId).delivery == Abandoned,
      parent.started.get(yInstanceId).arguments == Set(),
      reserved.forall(grant => parent.outbox.keys().exists(id => {
        val entry = parent.outbox.get(id)
        entry.message == Revoke(grant) and (entry.delivery == Pending or not(isLive(provider.issuer, grant.key)))
      })),
    },
  }
}

module preparationSound {
  import preparationModel(CANCEL_UNUSED = true, KEEP_SEQUENCE = true).* from "./preparationModel"
}
module preparationWithoutCancellation {
  import preparationModel(CANCEL_UNUSED = false, KEEP_SEQUENCE = true).* from "./preparationModel"
}
module preparationWithoutSequence {
  import preparationModel(CANCEL_UNUSED = true, KEEP_SEQUENCE = false).* from "./preparationModel"
}
