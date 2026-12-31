import OuroIdeas
import OuroIdeasService

extension Ideas {
    /// "Got an idea?", on this app's own board.
    static func board() -> Ideas {
        #if DEBUG
        // For made-up ideas, so nobody meets a test on the real board.
        let board = "rehearsal"
        #else
        let board = "starter-app"
        #endif
        var store = IdeasStore.service(board: board)
        // It would look up what somebody is still writing. Nothing they write leaves the phone before they press Send.
        store.find = nil
        return Ideas(
            words: IdeasWords(
                app: "Starter App",
                // Better with things from this app in them, such as "is there a poo missing from the wheel?".
                questions: ["what bugs you every single time?", "what do you keep looking for and not finding?"],
                readBy: ["Cloudflare"]),
            store: store)
    }
}
