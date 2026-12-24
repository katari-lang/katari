// -*- mode: Bluespec; -*-
/// 操作の拒否と子の失敗、宣言と非同期送信の完了が交差する場面。
module failureModel {
  import common.* from "./common"
  import resource.* from "./resource"
  import component.* from "./component"
  import scenarios.* from "./scenarios"

  const KEEP_DECLARATION: bool
  const KEEP_FAILURE: bool
  const REJECT_OPERATION: bool
  const DISTINGUISH_UNCERTAINTY: bool
  pure val sender = xStarted.get("b")
  pure val prepared = xSink.fold(sender, (current, sink) => prepareEmit(current, x, sink))
  pure val sending = finishPreparation(prepared, sender.next, false)
  pure val changed = handleRevise(sending, "a", 1, 1, Set(), true).endpoint
  pure val committing = if (KEEP_DECLARATION) commitRevision(changed, x, 1) else changed
  pure val stopping = commitDispose(handleDispose(sending, "a", 1).endpoint, x)
  pure val launching = yLaunched.get("b")
  pure val delegates = launching.outbox.keys().filter(id => launching.outbox.get(id).delivery == Pending)
  pure val cause = problem("tag:example.org,2026:error:cleanup")

  var checked: bool
  var branch: int
  action init = all { checked' = true, branch' = 0 }
  action step = {
    nondet choice = oneOf(1.to(7))
    all {
      branch' = choice,
      checked' = if (choice == 1) {
        val finished = receiveAnswer(committing, sender.next, Done)
        committing.hosted.get(x).appliedRevision == 0 and finished.hosted.get(x).appliedRevision == 1
      } else if (choice == 2) {
        val replied = receiveAnswer(stopping, sender.next, Declined(REVOKED))
        // 対照では解放宣言後に届いた失敗を終了結果から落とす。
        val finished = finishDispose(if (KEEP_FAILURE) replied else
          { ...replied, hosted: replied.hosted.setBy(x, row => { ...row, failure: None }) }, x)
        mayFinishDispose(replied, x) and finished.outbox.get(replied.next).message == Report({
          instanceId: 1,
          event: Disposed(Crashed(problem("tag:katari-lang.dev,2026:error:operation-rejected"))),
        })
      } else if (choice == 3) {
        val refused = delegates.fold(launching, (current, id) => receiveAnswer(current, id, Declined(REVOKED)))
        val result = if (REJECT_OPERATION) refused else panic(refused, x)
        delegates.size() == 1 and result.hosted.get(x).failure == None and not(result.started.has(yInstanceId)) and
          result.lastRejection == Some({ instanceId: yInstanceId, operation: Startup, code: REVOKED })
      } else if (choice == 4) {
        val beforeSend = abandon(prepared, sender.next)
        val timedOut = if (DISTINGUISH_UNCERTAINTY) abandon(stopping, sender.next) else beforeSend
        beforeSend.hosted.get(x).failure == Some(problem("tag:katari-lang.dev,2026:error:delivery-failed")) and
          timedOut.hosted.get(x).failure == Some(problem("tag:katari-lang.dev,2026:error:delivery-unknown"))
      } else if (choice == 5) {
        val launched = start(initial.get("a"), Set(), rootOf("b"), Set())
        val notified = handleReport(launched, "b", 1, Panicked(cause)).endpoint
        not(launched.started.get(1).initialized) and notified.started.get(1).disposeSent and
          childFailure(launched, "b", 1, Panicked(cause)) == Some(cause) and
          receiveAnswer(notified, 2, Done) == notified
      } else {
        val sent = revise(xStarted.get("a"), 1, Set())
        val refused = reviseAnswered(sent, 1, 1, Declined(INVALID_PARAMS))
        val outcome = if (choice == 6) Completed else Crashed(cause)
        val ended = handleReport(refused, "b", 1, Disposed(outcome)).endpoint
        ended.lastRejection == Some({ instanceId: 1, operation: Update(1), code: INVALID_PARAMS }) and
          ended.lastEnd == Some({ instanceId: 1, outcome: outcome }) and
          childFailure(refused, "b", 1, Disposed(outcome)) == (if (choice == 6) None else Some(cause))
      },
    }
  }
  val resumed = branch == 1
  val lateFailure = branch == 2
  val refusedStart = branch == 3
  val lostAnswer = branch == 4
  val beforeAcceptance = branch == 5
  val rejectedThenCompleted = branch == 6
  val rejectedThenFailed = branch == 7
}

module failureSound {
  import failureModel(KEEP_DECLARATION = true, KEEP_FAILURE = true, REJECT_OPERATION = true, DISTINGUISH_UNCERTAINTY = true).* from "./failureModel"
}
module failureWithoutDeclaration {
  import failureModel(KEEP_DECLARATION = false, KEEP_FAILURE = true, REJECT_OPERATION = true, DISTINGUISH_UNCERTAINTY = true).* from "./failureModel"
}
module failureWithoutLateFailure {
  import failureModel(KEEP_DECLARATION = true, KEEP_FAILURE = false, REJECT_OPERATION = true, DISTINGUISH_UNCERTAINTY = true).* from "./failureModel"
}
module failureWithParentPanic {
  import failureModel(KEEP_DECLARATION = true, KEEP_FAILURE = true, REJECT_OPERATION = false, DISTINGUISH_UNCERTAINTY = true).* from "./failureModel"
}
module failureWithoutUncertainty {
  import failureModel(KEEP_DECLARATION = true, KEEP_FAILURE = true, REJECT_OPERATION = true, DISTINGUISH_UNCERTAINTY = false).* from "./failureModel"
}
