import Foundation

/// What the host tells an app's shared code: one thing that happened, and when.
///
/// Every message gets one ``OuroAppReply``, and the next one waits for it. Core's `Message`, in `app-host.mts`.
public struct OuroAppMessage: Sendable, Equatable {
    /// The version of these shapes.
    static let version = 3

    /// When it happened, in whole milliseconds since 1970.
    public var now: Int64
    public var content: Content

    public init(now: Int64, _ content: Content) {
        self.now = now
        self.content = content
    }

    public enum Content: Sendable, Equatable {
        /// The first message, and again when another copy of the app has changed the store. What you read before is out of date: read it again,
        /// and keep only what a person did that isn't saved yet.
        case start(Start)
        /// A person did something.
        case event(OuroAppEvent)
        /// A job ended.
        case answer(id: String, OuroAppAnswer)
        /// The time asked for with ``OuroAppReply/wakeAt`` has come.
        case wake
        /// Something was left to do, by another process or for a brain that stopped. It can come twice, with the same id. Name it in
        /// ``OuroAppReply/errandsDone`` when it's finished with.
        case errand(id: String, OuroAppValue)
        case life(Life)
        case device(DeviceChange)
    }

    /// Where the app is.
    public enum Life: String, Sendable {
        case foreground, background
        /// The last message. The reply can still save, and jobs marked ``OuroAppJob/finish`` still run.
        case closing
    }

    public struct Start: Sendable, Equatable {
        /// The kinds of job this host does, the app's own `App.` kinds among them.
        public var capabilities: [String]
        /// The link that opened the app.
        public var link: String?
        /// 32 random bytes, new each time, to make ids from.
        public var seed: Data
        public var device: Device

        public init(capabilities: [String], link: String? = nil, seed: Data, device: Device) {
            self.capabilities = capabilities
            self.link = link
            self.seed = seed
            self.device = device
        }
    }

    public struct Device: Sendable, Equatable {
        public var timeZone: OuroAppTimeZone
        /// The region's first day of the week: 1 is Monday and 7 is Sunday. `Calendar.firstWeekday` counts from Sunday instead.
        public var firstDayOfWeek: Int
        /// A BCP 47 tag, such as nb-NO.
        public var language: String
        public var isOnline: Bool
        /// 1 is the system's standard size.
        public var textSize: Double
        public var reducedMotion: Bool
        /// A foldable's hinge is shut, so only its outer screen shows. False on a device that doesn't fold, and where the system can't say.
        public var foldedShut: Bool

        public init(timeZone: OuroAppTimeZone, firstDayOfWeek: Int, language: String, isOnline: Bool, textSize: Double, reducedMotion: Bool,
                    foldedShut: Bool) {
            self.timeZone = timeZone
            self.firstDayOfWeek = firstDayOfWeek
            self.language = language
            self.isOnline = isOnline
            self.textSize = textSize
            self.reducedMotion = reducedMotion
            self.foldedShut = foldedShut
        }

        /// A device that isn't folded shut.
        public init(timeZone: OuroAppTimeZone, firstDayOfWeek: Int, language: String, isOnline: Bool, textSize: Double, reducedMotion: Bool) {
            self.init(timeZone: timeZone, firstDayOfWeek: firstDayOfWeek, language: language, isOnline: isOnline, textSize: textSize,
                      reducedMotion: reducedMotion, foldedShut: false)
        }
    }

    public enum DeviceChange: Sendable, Equatable {
        case link(String)
        case push(OuroAppValue)
        /// The system's own way back. Apple's host never sends it, because Apple's systems have none outside an app's own screen.
        case back
        /// The zone or its rules changed, or time has moved on. It takes the place of the whole one before it.
        case timeZone(OuroAppTimeZone)
        /// 1 is Monday and 7 is Sunday.
        case firstDayOfWeek(Int)
        case language(String)
        case online(Bool)
        case textSize(Double)
        case reducedMotion(Bool)
        /// A foldable was shut, or opened again.
        case foldedShut(Bool)
    }
}

/// What a person did to a part of the screen. Core's `ScreenEventMessage`.
public struct OuroAppEvent: Sendable, Equatable {
    /// The part's id.
    public var id: String
    /// The event's name, such as `press`.
    public var name: String
    public var value: [String: OuroAppValue]?
    /// How it arrived, for the app's record only: a program can send any of them.
    public var origin: String?

    public init(id: String, _ name: String, value: [String: OuroAppValue]? = nil, origin: String? = nil) {
        self.id = id
        self.name = name
        self.value = value
        self.origin = origin
    }
}

/// How a job ended.
public enum OuroAppAnswer: Sendable, Equatable {
    /// What the job gives back: ``OuroAppValue/bytes(_:)`` for a file, a key or random bytes; an object with `status`, `headers` and
    /// `body` for a request; ``OuroAppValue/null`` for a save.
    case ok(OuroAppValue)
    case failed(OuroAppFailure)

    public var value: OuroAppValue? { if case .ok(let value) = self { value } else { nil } }
    public var failure: OuroAppFailure? { if case .failed(let failure) = self { failure } else { nil } }
}

/// Why a job didn't work. Core's `JobError`.
public enum OuroAppFailure: String, Error, Sendable, CaseIterable {
    case missing, damaged
    /// It's there, but can't be read right now.
    case locked
    case offline, refused
    /// It ran past its time. It may have happened all the same.
    case timedOut = "timed-out"
    case cancelled
    /// The host doesn't know this kind of job.
    case unsupported
}

// MARK: JSON

/// A message or a reply on its way to or from shared code that isn't Swift. Core's `AppHostPacket`.
///
/// In the JSON, a field that holds bytes has a number: which of `bytes` it is, from 0. No two fields have the same one.
public struct OuroAppPacket: Sendable, Equatable {
    public var json: Data
    public var bytes: [Data]

    public init(json: Data, bytes: [Data] = []) {
        self.json = json
        self.bytes = bytes
    }
}

extension OuroAppMessage {
    /// The message for shared code that isn't Swift: core's JSON, with its bytes beside it.
    public func packed() throws -> OuroAppPacket {
        let (value, bytes) = halves
        return OuroAppPacket(json: try value.json(), bytes: bytes)
    }

    /// The JSON, where each field that may hold bytes has their place in the list instead.
    private var halves: (value: OuroAppValue, bytes: [Data]) {
        guard case .object(var out) = value else { return (value, []) }
        switch content {
        case .start(let start):
            out["seed"] = 0
            return (.object(out), [start.seed])
        case .answer(_, .ok(.bytes(let bytes))):
            out["result"] = ["ok": true, "value": 0]
            return (.object(out), [bytes])
        case .answer(_, .ok(.object(var response))):
            guard let body = response["body"]?.bytes else { break }
            response["body"] = 0
            out["result"] = ["ok": true, "value": .object(response)]
            return (.object(out), [body])
        default: break
        }
        return (value, [])
    }

    var value: OuroAppValue {
        var out: [String: OuroAppValue] = ["v": .integer(Int64(Self.version)), "now": .integer(now)]
        func add(_ type: String, _ more: [String: OuroAppValue] = [:]) {
            out["type"] = .string(type)
            out.merge(more) { $1 }
        }
        switch content {
        case .start(let start):
            add("start", ["capabilities": .array(start.capabilities.map(OuroAppValue.string)), "link": start.link.map(OuroAppValue.string) ?? .null,
                          "seed": .bytes(start.seed), "device": start.device.value])
        case .event(let event):
            add("event", ["id": .string(event.id), "event": .string(event.name)])
            if let value = event.value { out["value"] = .object(value) }
            if let origin = event.origin { out["origin"] = .string(origin) }
        case .answer(let id, .ok(let value)):
            add("answer", ["id": .string(id), "result": ["ok": true, "value": value]])
        case .answer(let id, .failed(let failure)):
            add("answer", ["id": .string(id), "result": ["ok": false, "error": .string(failure.rawValue)]])
        case .wake: add("wake")
        case .errand(let id, let value): add("errand", ["id": .string(id), "value": value])
        case .life(let life): add("life", ["state": .string(life.rawValue)])
        case .device(let change):
            add("device", ["change": .string(change.name)])
            if let value = change.value { out["value"] = value }
        }
        return .object(out)
    }

    /// Why a brain can't be sent this, or nil when it can.
    var problem: String? {
        func text(_ value: String, _ name: String) -> String? { value.isBlank ? "\(name): expected a non-empty string" : nil }
        func weekday(_ day: Int) -> String? { (1...7).contains(day) ? nil : "firstDayOfWeek: expected 1 to 7" }
        let wrong: String? = switch content {
        case .start(let start):
            start.seed.count != 32 ? "seed: expected 32 bytes"
                : start.device.textSize <= 0 ? "textSize: expected a positive number"
                : Set(start.capabilities).count != start.capabilities.count ? "capabilities: each is there once"
                : start.link.flatMap { text($0, "link") } ?? start.device.timeZone.problem ?? weekday(start.device.firstDayOfWeek)
                ?? text(start.device.language, "language")
        case .event(let event): text(event.id, "id") ?? text(event.name, "event")
        case .device(.link(let link)): text(link, "link")
        case .device(.timeZone(let zone)): zone.problem
        case .device(.firstDayOfWeek(let day)): weekday(day)
        case .device(.language(let tag)): text(tag, "language")
        case .device(.textSize(let size)): size > 0 ? nil : "textSize: expected a positive number"
        case .answer, .wake, .errand, .life, .device: nil
        }
        return wrong ?? halves.value.problem
    }

    /// A link or a push: what a person or a server sent the app for, which is worth waking for. A changed text size isn't.
    var isCall: Bool {
        switch content {
        case .device(.link), .device(.push): true
        default: false
        }
    }

    var isClosing: Bool { content == .life(.closing) }
}

extension OuroAppMessage.Device {
    var value: OuroAppValue {
        ["timeZone": timeZone.value, "firstDayOfWeek": .integer(Int64(firstDayOfWeek)), "language": .string(language), "network": .string(isOnline ? "online" : "offline"), "textSize": .plain(textSize),
         "reducedMotion": .bool(reducedMotion), "foldedShut": .bool(foldedShut)]
    }
}

extension OuroAppMessage.DeviceChange {
    var name: String {
        switch self {
        case .link: "link"
        case .push: "push"
        case .back: "back"
        case .timeZone: "timeZone"
        case .firstDayOfWeek: "firstDayOfWeek"
        case .language: "language"
        case .online: "network"
        case .textSize: "textSize"
        case .reducedMotion: "reducedMotion"
        case .foldedShut: "foldedShut"
        }
    }

    var value: OuroAppValue? {
        switch self {
        case .link(let value), .language(let value): .string(value)
        case .timeZone(let value): value.value
        case .firstDayOfWeek(let value): .integer(Int64(value))
        case .push(let value): value
        case .back: nil
        case .online(let value): .string(value ? "online" : "offline")
        case .textSize(let value): .plain(value)
        case .reducedMotion(let value), .foldedShut(let value): .bool(value)
        }
    }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
