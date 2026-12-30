import Foundation
import os

enum SayAndCrash {
    static func ifAsked() {
        guard let copy = ProcessInfo.processInfo.environment["PROOF"] else { return }
        let given = ProcessInfo.processInfo.environment["OS_ACTIVITY_DT_MODE"] ?? "unset"
        print("PRINT-LINE \(copy) given=\(given)")
        fflush(stdout)
        Logger(subsystem: "bot.ouro.proof", category: "proof").notice("LOG-LINE \(copy, privacy: .public)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { fatalError("CRASH-LINE \(copy)") }
    }
}
