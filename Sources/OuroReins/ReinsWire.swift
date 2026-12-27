import Foundation
public import OuroAX

/// The line protocol, the same on stdin and stdout, the debug socket and in tests.
///
/// Each request is one line, as JSON or as text:
///
/// ```
/// ls
/// do openRecipe {"id":"r1"}
/// {"id":1,"op":"ls"}
/// {"id":2,"op":"do","action":"openRecipe","input":{"id":"r1"}}
/// ```
///
/// Each reply is one line of JSON with sorted keys: `{"id":…,"ok":true,"screen":{…}}`, or with `"ok":false` and an
/// `"error"` in Ouro AX's problem shape. `id` is echoed when the request had one. A blank line or one starting with `#`
/// gets no reply.
///
/// One reply is shorter: on a command line, a `do` that worked with another request after it gives `action_names`, the
/// actions' names, instead of `actions`, because the agent has already chosen what comes next (``ReinsCommandLine``).
public enum ReinsWire {
    /// Handles one request line; nil for a blank or comment line.
    @MainActor
    public static func handle(_ line: String, session: ReinsSession) async -> String? {
        await respond(line, session: session).map(encode)
    }

    /// As ``handle(_:session:)``, for the `number`th request of a connection, which a broken one is named by.
    @MainActor
    static func handle(_ line: String, number: Int, session: ReinsSession) async -> String? {
        await respond(line, number: number, session: session).map(encode)
    }

    /// What `help` answers: the protocol in a few lines, so an agent that finds the socket or the tool can learn it there.
    public static let help: [String] = [
        #"command line: each argument is one whole request, in quotes: ls 'do openRecipe {"id":"r1"}' ls (with none, requests are read from stdin, one a line)"#,
        "command line: every run starts the app afresh, so send all the steps of a sequence in one run",
        "ls: the focused screen: focus, path, state, context (ancestor states) and actions (with input JSON Schema)",
        "do <action> [json]: run an action on the focused screen; refused with the valid actions when it isn't offered",
        #"JSON form: {"id":1,"op":"ls"} or {"id":2,"op":"do","action":"<name>","input":{...}}; id is echoed"#,
        "every reply is one JSON line: {ok, screen} or {ok:false, error:{code,exit,thing,problem,fix,message}, screen}; screen is the one after the request, so no ls is needed to see it",
        "command line, given arguments: a do that worked and isn't the last request gives screen.action_names (names only) instead of screen.actions; put an ls after it when you need those actions' inputs",
        "help, --help or -h: this",
        "exit codes: 0 every request succeeded, 2 one was refused, 1 an action failed, 3 something tried to reach the network",
        "error codes: action-unavailable, input-invalid, input-unexpected, action-failed, bad-request",
    ]

    /// Whether `line` gets a reply: it isn't blank and isn't a `#` comment.
    static func isRequest(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && !text.hasPrefix("#")
    }

    /// `anotherFollows` says that the sender has already sent a request after this one, so a `do` that works only names
    /// the actions (docs/decisions/2026-12-27-reins-shorter-replies.md).
    @MainActor
    static func respond(_ line: String, number: Int? = nil, anotherFollows: Bool = false, session: ReinsSession) async -> Response? {
        guard isRequest(line) else { return nil }
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let request: Request
        switch parse(text, number: number) {
        case .success(let parsed): request = parsed
        case .failure(let failure):
            return Response(id: failure.id, ok: false, error: failure.problem, screen: session.ls())
        }
        switch request.op {
        case .ls:
            return Response(id: request.id, ok: true, error: nil, screen: session.ls())
        case .help:
            return Response(id: request.id, ok: true, error: nil, screen: session.ls(), help: help)
        case .do(let action, let input):
            let reply = await session.perform(action, input: input)
            return Response(id: request.id, ok: reply.ok, error: reply.error, screen: reply.screen, namesActionsOnly: reply.ok && anotherFollows)
        }
    }

    /// Serves every line from `lines` in order, writing each reply with `write`.
    @MainActor
    public static func serve<Lines: AsyncSequence>(
        _ lines: Lines,
        session: ReinsSession,
        write: (String) -> Void
    ) async throws where Lines.Element == String {
        var number = 1
        for try await line in lines {
            guard let response = await respond(line, number: number, session: session) else { continue }
            number += 1
            write(encode(response))
        }
    }

    struct Request {
        enum Op { case ls, help, `do`(String, ReinsValue?) }
        var id: ReinsValue?
        var op: Op
    }

    struct Response: Encodable {
        var id: ReinsValue?
        var ok: Bool
        var error: OuroAX.Problem?
        var screen: ReinsScreen
        var help: [String]? = nil
        /// Gives the screen's actions as `action_names`, their names, instead of `actions`.
        var namesActionsOnly = false

        private enum CodingKeys: String, CodingKey { case id, ok, error, screen, help }
        private enum ScreenKeys: String, CodingKey { case focus, path, state, context, actionNames = "action_names" }

        func encode(to encoder: any Encoder) throws {
            var reply = encoder.container(keyedBy: CodingKeys.self)
            try reply.encodeIfPresent(id, forKey: .id)
            try reply.encode(ok, forKey: .ok)
            try reply.encodeIfPresent(error, forKey: .error)
            try reply.encodeIfPresent(help, forKey: .help)
            guard namesActionsOnly else { return try reply.encode(screen, forKey: .screen) }
            var short = reply.nestedContainer(keyedBy: ScreenKeys.self, forKey: .screen)
            try short.encode(screen.focus, forKey: .focus)
            try short.encode(screen.path, forKey: .path)
            try short.encode(screen.state, forKey: .state)
            try short.encode(screen.context, forKey: .context)
            try short.encode(screen.actionNames, forKey: .actionNames)
        }
    }

    struct ParseFailure: Error {
        var id: ReinsValue?
        var problem: OuroAX.Problem
    }

    /// Where JSON stopped making sense, such as `reading stopped at character 3, at "nope"`.
    static func whereReadingStopped(_ error: any Error, in text: String) -> String {
        let key = "NSJSONSerializationErrorIndex"
        // JSONDecoder gives an index for every break but one: text that ends too soon.
        if case DecodingError.dataCorrupted(let context) = error, let cause = context.underlyingError as NSError?, cause.userInfo[key] == nil {
            return "it ends before the JSON does"
        }
        // Its index is one late at a key without quotes, and it gives none for a bad number or escape, so the place comes
        // from JSONSerialization, in bytes.
        var stopped: Int?
        do { _ = try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed) } catch {
            stopped = (error as NSError).userInfo[key] as? Int
        }
        guard let index = stopped, index < text.utf8.count else { return "it couldn't be read" }
        let before = String(decoding: text.utf8.prefix(index), as: UTF8.self)
        return "reading stopped at character \(before.count + 1), at `\(text.dropFirst(before.count).prefix(20))`"
    }

    static func parse(_ text: String, number: Int? = nil) -> Result<Request, ParseFailure> {
        func bad(_ problem: String, id: ReinsValue? = nil) -> Result<Request, ParseFailure> {
            .failure(ParseFailure(id: id, problem: ReinsProblem.badRequest(problem, number: number)))
        }
        if text.hasPrefix("{") {
            let value: ReinsValue
            do { value = try ReinsValue(json: text) } catch {
                return bad("it starts with { but isn't JSON: \(whereReadingStopped(error, in: text))")
            }
            switch value["op"]?.stringValue {
            case "ls":
                return .success(Request(id: value["id"], op: .ls))
            case "help":
                return .success(Request(id: value["id"], op: .help))
            case "do":
                guard let action = value["action"]?.stringValue, !action.isEmpty else {
                    return bad("a do request needs an \"action\" string", id: value["id"])
                }
                return .success(Request(id: value["id"], op: .do(action, value["input"])))
            default:
                return bad("\"op\" must be \"ls\", \"do\" or \"help\"", id: value["id"])
            }
        }
        let parts = text.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        switch parts.first {
        case "ls" where parts.count == 1:
            return .success(Request(id: nil, op: .ls))
        case "help" where parts.count == 1, "--help" where parts.count == 1, "-h" where parts.count == 1:
            return .success(Request(id: nil, op: .help))
        case "do" where parts.count >= 2:
            guard parts.count == 3 else { return .success(Request(id: nil, op: .do(parts[1], nil))) }
            do {
                return .success(Request(id: nil, op: .do(parts[1], try ReinsValue(json: parts[2]))))
            } catch {
                return bad("the input after `do \(parts[1])` isn't JSON: \(whereReadingStopped(error, in: parts[2]))")
            }
        default:
            return bad("unknown request `\(text)`")
        }
    }

    static func encode(_ response: Response) -> String {
        if let data = try? ReinsValue.encoder.encode(response) { return String(decoding: data, as: UTF8.self) }
        // Never an empty line: a reply that can't be encoded says so, keeping the request's id.
        let fallback = Response(id: response.id, ok: false, error: OuroAX.Problem(code: "reply-unencodable", exit: 1, thing: "reply", problem: "the reply couldn't be encoded as JSON", fix: "keep node state to plain JSON values"),
                                screen: ReinsScreen(focus: response.screen.focus, path: response.screen.path, state: .null, context: [:], actions: []))
        return String(decoding: (try? ReinsValue.encoder.encode(fallback)) ?? Data(#"{"ok":false}"#.utf8), as: UTF8.self)
    }

    /// Splits bytes into request lines at `\n` only (a trailing `\r` is dropped), the same on stdin and the socket. JSON
    /// strings may hold U+2028 and U+2029, so splitting on every Unicode line break would cut a valid request in two.
    static func lines<Bytes: AsyncSequence>(_ bytes: Bytes) -> AsyncThrowingStream<String, any Error> where Bytes.Element == UInt8, Bytes: Sendable {
        AsyncThrowingStream { continuation in
            let task = Task {
                var pending: [UInt8] = []
                do {
                    for try await byte in bytes {
                        if byte == UInt8(ascii: "\n") {
                            continuation.yield(line(pending))
                            pending.removeAll(keepingCapacity: true)
                        } else {
                            pending.append(byte)
                        }
                    }
                    if !pending.isEmpty { continuation.yield(line(pending)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func line(_ bytes: some Collection<UInt8>) -> String {
        var text = String(decoding: bytes, as: UTF8.self)
        if text.hasSuffix("\r") { text.removeLast() }
        return text
    }
}

/// A headless `ls`/`do` command line for an app's core, in a few lines of the app's own executable target:
///
/// ```swift
/// @main struct SpoonjoyReins {
///     static func main() async { await ReinsCommandLine.run(ReinsSession(root: { app.reinsNode })) }
/// }
/// ```
///
/// With arguments, each one is a request line (`spoonjoy-reins ls 'do openRecipe {"id":"r1"}' ls`); a `do` left unquoted
/// (`do openRecipe '{"id":"r1"}'`) is read as one request too. Without, it reads requests from stdin until it ends, and
/// says how it works on stderr when there were none. Given arguments, a `do` that worked and isn't the last request
/// answers with the actions' names only (`action_names`); an `ls`, a refusal and the last reply give `actions` whole. `--help` or `-h` prints the help and starts nothing. It exits 0
/// when every request succeeded, 2 when one was refused, and 1 when an action failed, so a script can tell the two apart. With `blockNetwork` (the default) it runs under
/// ``ReinsNetworkGuard`` and exits 3, listing the requests on stderr, when anything tried to reach the network. Build
/// the session inside `makeSession`, so the guard is already up when the app's stores and sessions are made.
public enum ReinsCommandLine {
    @MainActor
    public static func run(
        arguments: [String] = Array(CommandLine.arguments.dropFirst()),
        blockNetwork: Bool = true,
        settle: Duration = .zero,
        _ makeSession: @MainActor () async throws -> ReinsSession
    ) async -> Never {
        if asksForHelp(arguments) { printHelp() }
        let guardrail = blockNetwork ? await ReinsNetworkGuard.begin() : nil
        let session: ReinsSession
        do {
            session = try await makeSession()
        } catch {
            guardrail?.end()
            FileHandle.standardError.write(Data("reins: couldn't build the session: \(error)\n".utf8))
            exit(1)
        }
        let worst = await serve(session, arguments: arguments)
        // Let work the last action scheduled (a debounced save or sync) start, so a late request is caught too.
        if settle > .zero { try? await Task.sleep(for: settle) }
        if let attempts = guardrail?.end(), !attempts.isEmpty {
            FileHandle.standardError.write(Data("reins: \(ReinsNetworkGuard.problem(attempts).message)\n".utf8))
            exit(3)
        }
        exit(worst)
    }

    /// Serves `session` with no network guard; prefer ``run(arguments:blockNetwork:settle:_:)``.
    @MainActor
    public static func run(_ session: ReinsSession, arguments: [String] = Array(CommandLine.arguments.dropFirst())) async -> Never {
        if asksForHelp(arguments) { printHelp() }
        exit(await serve(session, arguments: arguments))
    }

    static func asksForHelp(_ arguments: [String]) -> Bool { arguments.contains { $0 == "--help" || $0 == "-h" } }

    private static func printHelp() -> Never {
        print(ReinsWire.help.joined(separator: "\n"))
        exit(0)
    }

    /// The request lines in `arguments`. A lone `do` is no request, so it takes the action after it, and the input after
    /// that when there is one: JSON that isn't a request of its own.
    static func requests(from arguments: [String]) -> [String] {
        var lines: [String] = [], rest = arguments[...]
        while let first = rest.popFirst() {
            var line = first
            if first == "do", let action = rest.popFirst() {
                line += " " + action
                if !action.contains(" "), let input = rest.first, input.hasPrefix("{"),
                   !["ls", "do", "help"].contains((try? ReinsValue(json: input))?["op"]?.stringValue) {
                    line += " " + input
                    rest.removeFirst()
                }
            }
            lines.append(line)
        }
        return lines
    }

    @MainActor
    static func serve(_ session: ReinsSession, arguments: [String], write: (String) -> Void = { print($0); fflush(stdout) }) async -> Int32 {
        var worst: Int32 = 0, number = 1
        func run(_ line: String, anotherFollows: Bool = false) async {
            guard let response = await ReinsWire.respond(line, number: number, anotherFollows: anotherFollows, session: session) else { return }
            number += 1
            write(ReinsWire.encode(response))
            if let error = response.error { worst = worst == 1 ? 1 : (error.exit == 1 ? 1 : 2) }
        }
        if arguments.isEmpty {
            do {
                for try await line in ReinsWire.lines(FileHandle.standardInput.bytes) { await run(line) }
            } catch {
                FileHandle.standardError.write(Data("reins: reading stdin failed: \(error)\n".utf8))
                exit(1)
            }
            if number == 1 {
                FileHandle.standardError.write(Data("reins: no requests on stdin\n\(ReinsWire.help.joined(separator: "\n"))\n".utf8))
            }
        } else {
            let lines = requests(from: arguments).filter(ReinsWire.isRequest)
            for (index, line) in lines.enumerated() { await run(line, anotherFollows: index < lines.count - 1) }
        }
        return worst
    }
}
