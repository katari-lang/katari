// -*- mode: Bluespec; -*-
/// 反映と終了の報告が要求や別の報告を追い越す場合を検査する。
module reportModel {
  import common.* from "./common"
  import lifetime.* from "./lifetime"
  import resource.* from "./resource"
  import component.* from "./component"
  import scenarios.* from "./scenarios"

  const KEEP_OUTCOME: bool
  const CHECK_VERSION: bool
  const NOTIFY_ONCE: bool
  pure val cause: Problem = { reason: "tag:example.org,2026:error:custom", diagnostics: "source.ktr:42" }
  var notified: Option[Problem]
  var duplicate: bool
  var startingEndpoint: Endpoint
  var hostingEndpoint: Endpoint
  var rejected: bool
  var staleCommitted: bool
  var finalFirst: bool
  var early: bool

  pure val first = revise(xStarted.get("a"), 1, Set(Own(sinkOf("a"))))
  pure val second = revise(first, 1, Set())
  pure val received = handleRevise(xStarted.get("b"), "a", 1, 2, Set(), true).endpoint
  action init = all {
    startingEndpoint' = second, hostingEndpoint' = received,
    notified' = None, duplicate' = false,
    rejected' = false, staleCommitted' = false, finalFirst' = false, early' = false,
  }

  action deliverRejection = all {
    startingEndpoint' = if (CHECK_VERSION) reviseAnswered(startingEndpoint, 1, 1, Declined(INVALID_PARAMS)) else dispose(startingEndpoint, 1),
    notified' = notified, duplicate' = duplicate,
    hostingEndpoint' = hostingEndpoint, rejected' = true, staleCommitted' = staleCommitted, finalFirst' = finalFirst, early' = early,
  }
  action commitOld = {
    val changed = commitRevision(hostingEndpoint, x, if (CHECK_VERSION) 1 else 2)
    all {
      notified' = notified, duplicate' = duplicate,
      startingEndpoint' = startingEndpoint, hostingEndpoint' = changed, rejected' = rejected,
      staleCommitted' = (staleCommitted or changed != hostingEndpoint), finalFirst' = finalFirst, early' = early,
    }
  }
  action stop = {
    val stopping = handleDispose(hostingEndpoint, "a", 1).endpoint
    val failed = panicWith(stopping, x, cause)
    all {
      mayFinishDispose(failed, x),
      notified' = notified, duplicate' = duplicate,
      hostingEndpoint' = finishDispose(failed, x),
      startingEndpoint' = dispose(startingEndpoint, 1),
      rejected' = rejected, staleCommitted' = staleCommitted, finalFirst' = finalFirst, early' = early,
    }
  }
  action deliver = {
    nondet id = oneOf(hostingEndpoint.outbox.keys().filter(each => hostingEndpoint.outbox.get(each).delivery == Pending))
    nondet lost = oneOf(Set(true, false))
    val entry = hostingEndpoint.outbox.get(id)
    val terminal = match entry.message {
      | Report(report) => match report.event { | Disposed(_) => true | _ => false }
      | _ => false
    }
    val message = if (terminal and not(KEEP_OUTCOME) and not(early))
      Report({ instanceId: 1, event: Disposed(Completed) }) else entry.message
    val notification = match message {
      | Report(report) => childFailure(startingEndpoint, "b", report.instanceId, report.event)
      | _ => None
    }
    val announce = if (NOTIFY_ONCE) notification else Some(cause)
    val handled = handle(startingEndpoint, "b", message, true)
    all {
      notified' = if (announce == None) notified else announce,
      duplicate' = (duplicate or (notified != None and announce != None)),
      startingEndpoint' = handled.endpoint,
      hostingEndpoint' = if (lost) hostingEndpoint else receiveAnswer(hostingEndpoint, id, handled.answer),
      early' = (early or not(terminal)), finalFirst' = (finalFirst or (terminal and not(early))),
      rejected' = rejected, staleCommitted' = staleCommitted,
    }
  }
  action step = if (hostingEndpoint.hosted.has(x)) any { deliverRejection, commitOld, stop } else any { deliver, deliverRejection }
  // TLC の有限化でも時刻は 0 で、連番は下位部分に収まる。
  pure def fits(endpoint: Endpoint): bool =
    endpoint.issuer.clock.now == 0 and endpoint.next < SUFFIX_SPACE and endpoint.issuer.next < SUFFIX_SPACE

  val safe = and {
    fits(startingEndpoint), fits(hostingEndpoint),
    not(staleCommitted), not(duplicate),
    not(early or finalFirst) or notified == Some(cause),
    not(hostingEndpoint.hosted.has(x)) or not(startingEndpoint.started.get(1).disposeRequested),
    startingEndpoint.lastEnd == None or startingEndpoint.lastEnd == Some({ instanceId: 1, outcome: Crashed(cause) }),
  }
}
module reportSound {
  import reportModel(KEEP_OUTCOME = true, CHECK_VERSION = true, NOTIFY_ONCE = true).* from "./reportModel"
}
module reportWithoutOutcome {
  import reportModel(KEEP_OUTCOME = false, CHECK_VERSION = true, NOTIFY_ONCE = true).* from "./reportModel"
}
module reportWithoutVersion {
  import reportModel(KEEP_OUTCOME = true, CHECK_VERSION = false, NOTIFY_ONCE = true).* from "./reportModel"
}
module reportWithoutDeduplication {
  import reportModel(KEEP_OUTCOME = true, CHECK_VERSION = true, NOTIFY_ONCE = false).* from "./reportModel"
}
