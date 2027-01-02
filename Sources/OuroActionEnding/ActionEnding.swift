/// How an action ended, as its own result tells it. `OuroAX` says it and `OuroHX` reports it, and this target is all they
/// share, so an app that uses only `OuroHX` doesn't link App Intents.
package enum ActionEnding: Sendable {
    case worked, failed
    /// There is no result yet: it's waiting its turn or for a person, or it was only a plan.
    case unfinished
}

/// A result that says how its action ended, so returning it isn't enough to have worked.
package protocol EndedAction {
    var ending: ActionEnding { get }
}
