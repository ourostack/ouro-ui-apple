/// There's a way to send an idea, under your intent is the unit: a control where people look for help or settings, one press
/// from where the app opens.
///
/// From Spoonjoy, whose only way was an email link in About, inside Settings, and Anyhoo, which had none (ouro-ui-apple#661).
public enum FeelIdeas {
    /// How the search went.
    public enum Look: Equatable, Sendable {
        /// The control is on the page the presses led to.
        case found
        /// That page has no such control.
        case missing
        /// A button to press on the way wasn't there.
        case noButton(String)
        /// That button was there, and covered or switched off.
        case cannotPress(String)
        /// The page goes on further than was looked at.
        case notAllSeen
        case unreadable
    }

    /// - Parameters:
    ///   - through: the buttons pressed on the way, from where the app opened.
    ///   - called: the words on the control.
    public static func check(_ look: Look, through: [String], called: String) -> FeelResult {
        let way = through.isEmpty ? "on the first screen" : "through " + through.map { "\"\($0)\"" }.joined(separator: ", then ")
        var findings: [FeelFinding] = []
        switch look {
        case .found:
            if through.count > 1 { findings.append(FeelFinding(what: "\"\(called)\" is \(way), \(through.count) presses from where the app opens")) }
        case .missing: findings.append(FeelFinding(what: "nothing called \"\(called)\" was found \(way)"))
        case .noButton(let name): findings.append(.couldNotCheck("there was no button \"\(name)\" to press"))
        case .cannotPress(let name): findings.append(.couldNotCheck("the button \"\(name)\" was there but couldn't be pressed"))
        case .notAllSeen: findings.append(.couldNotCheck("nothing called \"\(called)\" was seen \(way), but the page goes on further than was looked at"))
        case .unreadable: findings.append(.couldNotCheck("nothing could be read on screen \(way)"))
        }
        return FeelResult.judged(check: FeelCheck.hasAWayToSendAnIdea.name,
                                 passing: "\"\(called)\" is \(way)",
                                 failing: { _ in look == .found ? "the way to send an idea is buried" : "no way to send an idea was found" },
                                 measures: ["presses": Double(through.count)], findings: findings)
    }
}
