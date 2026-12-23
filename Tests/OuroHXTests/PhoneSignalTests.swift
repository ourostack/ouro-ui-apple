import Foundation
import OuroHXTesting
import Testing

@Suite struct PhoneSignalTests {
    let folder: URL
    let a: OuroPhoneSignals
    let b: OuroPhoneSignals

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ouro-phones-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        a = OuroPhoneSignals(role: .a, directory: folder)
        b = OuroPhoneSignals(role: .b, directory: folder)
    }

    @Test func aPhoneReadsWhatTheOtherPosted() throws {
        #expect(try b.read("invite") == nil)
        try a.post("invite", "k7qp2xwm")
        #expect(try b.read("invite") == "k7qp2xwm")
        #expect(try a.read("invite") == nil, "a phone never hears itself")
        try a.post("invite", "second")
        #expect(try b.wait(for: "invite", timeout: 0) == "second")
    }

    @Test func aWaitEndsWhenTheSignalComes() throws {
        var looks = 0
        let value = try b.wait(for: "joined", timeout: 60, pause: { _ in
            looks += 1
            if looks == 3 { try? a.post("joined") }
        })
        #expect(value == "")
        #expect(looks == 3)
    }

    @Test func aWaitGivesUpOnTimeOrWhenTheOtherPhoneEnds() throws {
        var now = Date(timeIntervalSince1970: 0)
        #expect(throws: OuroPhoneSignals.Problem.timedOut("joined", 5)) {
            try b.wait(for: "joined", timeout: 5, clock: { now }, pause: { now += $0 })
        }
        try Data().write(to: folder.appendingPathComponent("A.ended"))
        #expect(throws: OuroPhoneSignals.Problem.otherPhoneEnded("joined")) { try b.wait(for: "joined", timeout: 60) }
        try a.post("joined", "yes")
        #expect(try b.wait(for: "joined", timeout: 60) == "yes", "posted, then ended")
    }

    @Test func theRunnersVariablesSayWhichPhoneThisIs() throws {
        let set = ["OURO_PHONE": "B", "OURO_PHONES_DIR": folder.path]
        #expect(try OuroPhoneSignals(environment: set).role == .b)
        #expect(throws: OuroPhoneSignals.Problem.notSet("OURO_PHONE")) { try OuroPhoneSignals(environment: [:]) }
        #expect(throws: OuroPhoneSignals.Problem.notSet("OURO_PHONES_DIR")) { try OuroPhoneSignals(environment: ["OURO_PHONE": "A"]) }
        #expect(throws: OuroPhoneSignals.Problem.badName("../x")) { try a.post("../x") }
    }
}
