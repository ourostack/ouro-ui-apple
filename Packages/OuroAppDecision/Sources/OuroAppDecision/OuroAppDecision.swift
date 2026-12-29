import Foundation

public enum AppHostValue: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([AppHostValue])
    case object([String: AppHostValue])

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let decoded = try? value.decode(Bool.self) {
            self = .bool(decoded)
        } else if let decoded = try? value.decode(Decimal.self) {
            var rounded = Decimal()
            var input = decoded
            NSDecimalRound(&rounded, &input, 0, .plain)
            if rounded == decoded,
               (decoded < Decimal(Int64.min) || decoded > Decimal(Int64.max)) {
                throw DecodingError.dataCorruptedError(in: value, debugDescription: "Integer is outside the signed 64-bit range")
            } else if rounded == decoded {
                self = .integer(NSDecimalNumber(decimal: decoded).int64Value)
            } else {
                let number = NSDecimalNumber(decimal: decoded).doubleValue
                if !number.isFinite || (number.rounded() == number && abs(number) > 9_007_199_254_740_991) {
                    throw DecodingError.dataCorruptedError(in: value, debugDescription: "Number loses integer precision")
                }
                self = .number(number)
            }
        } else if let decoded = try? value.decode(Int64.self) {
            self = .integer(decoded)
        } else if let decoded = try? value.decode(Double.self) {
            if decoded.isFinite, decoded.rounded() == decoded,
               abs(decoded) > 9_007_199_254_740_991 {
                throw DecodingError.dataCorruptedError(in: value, debugDescription: "Number loses integer precision")
            } else {
                self = .number(decoded)
            }
        } else if let decoded = try? value.decode(String.self) {
            self = .string(decoded)
        } else if let decoded = try? value.decode([AppHostValue].self) {
            self = .array(decoded)
        } else if let decoded = try? value.decode([String: AppHostValue].self) {
            self = .object(decoded)
        } else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let decoded): try value.encode(decoded)
        case .integer(let decoded): try value.encode(decoded)
        case .number(let decoded): try value.encode(decoded)
        case .string(let decoded): try value.encode(decoded)
        case .array(let decoded): try value.encode(decoded)
        case .object(let decoded): try value.encode(decoded)
        }
    }

    public subscript(_ key: String) -> AppHostValue? {
        guard case .object(let fields) = self else { return nil }
        return fields[key]
    }

    public var fields: [String: AppHostValue]? {
        guard case .object(let fields) = self else { return nil }
        return fields
    }

    public var elements: [AppHostValue]? {
        guard case .array(let elements) = self else { return nil }
        return elements
    }

    public var text: String? {
        guard case .string(let text) = self else { return nil }
        return text
    }

    public var integer: Int64? {
        guard case .integer(let integer) = self else { return nil }
        return integer
    }

    public static func object(_ pairs: (String, AppHostValue)...) -> AppHostValue {
        .object(pairs.reduce(into: [:]) { $0[$1.0] = $1.1 })
    }
}

public struct OuroAppStep: Sendable, Equatable {
    public let effects: [AppHostValue]
    public let state: AppHostValue?

    public init(effects: [AppHostValue] = [], state: AppHostValue? = nil) {
        self.effects = effects
        self.state = state
    }
}

/// The deterministic message queue for an app host. Platform effects are returned as values, never performed here.
public struct OuroAppMachine: Sendable {
    private var hasLock = false
    private var hasMessageInFlight = false
    private var revision: Int64 = 0
    private var generation: Int64 = 0
    private var waitingMessages: [AppHostValue] = []
    private var runningJobs: [String: AppHostValue] = [:]

    public init() {}

    public mutating func step(_ input: AppHostValue) -> OuroAppStep {
        switch input["type"]?.text {
        case "open":
            return open(input)
        case "message":
            guard hasLock, let message = input["message"] else { return OuroAppStep() }
            waitingMessages.append(message)
            return sendNextIfReady()
        case "reply":
            return reply(input)
        case "job-result":
            return jobResult(input)
        default:
            return OuroAppStep()
        }
    }

    private mutating func open(_ input: AppHostValue) -> OuroAppStep {
        guard input["lock"]?.text == "acquired",
              let storeRevision = input["store"]?["revision"]?.integer,
              let start = input["start"] else { return OuroAppStep() }
        hasLock = true
        hasMessageInFlight = true
        revision = storeRevision
        generation = 1
        return OuroAppStep(
            effects: [
                .object(("type", .string("lock")), ("action", .string("acquire"))),
                send(start),
            ],
            state: .object(
                ("phase", .string("running")),
                ("lock", .string("held")),
                ("revision", .integer(revision)),
                ("generation", .integer(generation))
            )
        )
    }

    private mutating func reply(_ input: AppHostValue) -> OuroAppStep {
        guard hasLock,
              hasMessageInFlight,
              input["generation"]?.integer == generation,
              let reply = input["reply"] else { return OuroAppStep() }

        hasMessageInFlight = false
        var effects: [AppHostValue] = []
        for job in reply["jobs"]?.elements ?? [] {
            guard let id = job["id"]?.text else { continue }
            runningJobs[id] = job
            effects.append(.object(("type", .string("start-job")), ("job", job)))
        }
        effects += sendNextIfReady().effects
        return OuroAppStep(effects: effects)
    }

    private mutating func jobResult(_ input: AppHostValue) -> OuroAppStep {
        guard hasLock,
              input["generation"]?.integer == generation,
              let id = input["id"]?.text,
              runningJobs[id] != nil,
              let answer = input["answer"],
              let now = input["now"] else { return OuroAppStep() }
        runningJobs.removeValue(forKey: id)
        let message = AppHostValue.object(
            ("v", .integer(1)),
            ("now", now),
            ("type", .string("answer")),
            ("id", .string(id)),
            ("result", answer)
        )
        waitingMessages.append(message)
        return sendNextIfReady()
    }

    private mutating func sendNextIfReady() -> OuroAppStep {
        guard hasLock, !hasMessageInFlight, !waitingMessages.isEmpty else { return OuroAppStep() }
        let message = waitingMessages.removeFirst()
        hasMessageInFlight = true
        return OuroAppStep(effects: [send(message)])
    }

    private func send(_ message: AppHostValue) -> AppHostValue {
        .object(("type", .string("send")), ("message", message))
    }
}
