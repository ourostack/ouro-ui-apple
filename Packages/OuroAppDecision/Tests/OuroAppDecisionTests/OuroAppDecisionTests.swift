import Foundation
import Testing
@testable import OuroAppDecision

@Suite struct OuroAppDecisionTests {
    private static let casesURL = Bundle.module.url(forResource: "app-host.cases", withExtension: "json")!
    private static let implementedCaseIDs = ["messages-one-at-a-time"]
    private static let expectedCaseCount = 116
    private static let expectedPendingCount = 115

    private static func cases() throws -> AppHostValue {
        try JSONDecoder().decode(AppHostValue.self, from: Data(contentsOf: casesURL))
    }

    @Test func replaysEveryCaseAndNamesThePendingOnes() throws {
        let cases = try Self.cases()["cases"]!.elements!
        let caseIDs = cases.compactMap { $0["id"]?.text }
        let pendingCaseIDs = caseIDs.filter { !Self.implementedCaseIDs.contains($0) }

        #expect(caseIDs.count == Self.expectedCaseCount)
        #expect(Self.implementedCaseIDs == ["messages-one-at-a-time"])
        #expect(pendingCaseIDs.count == Self.expectedPendingCount)
        print("Pending app-host cases (\(pendingCaseIDs.count)): \(pendingCaseIDs.joined(separator: ", "))")

        for testCase in cases where Self.implementedCaseIDs.contains(testCase["id"]?.text ?? "") {
            let caseID = testCase["id"]!.text!
            var machine = OuroAppMachine()
            for (index, step) in testCase["steps"]!.elements!.enumerated() {
                let result = machine.step(step["input"]!)
                let expected = step["expect"]!
                #expect(result.effects == expected["effects"]?.elements, "\(caseID) step \(index) effects")
                if let expectedState = expected["state"] {
                    #expect(result.state == expectedState, "\(caseID) step \(index) state")
                } else {
                    #expect(result.state == nil, "\(caseID) step \(index) unexpected state")
                }
            }
        }
    }

    @Test func aChangedExpectedEffectIsDetected() throws {
        let testCase = try #require(Self.cases()["cases"]?.elements?.first { $0["id"]?.text == "messages-one-at-a-time" })
        let firstStep = try #require(testCase["steps"]?.elements?.first)
        let input = try #require(firstStep["input"])
        let expectedEffects = try #require(firstStep["expect"]?["effects"]?.elements)
        var machine = OuroAppMachine()
        let actual = machine.step(input)
        #expect(actual.effects == expectedEffects)
        var changedExpectation = expectedEffects
        var changedFirstEffect = try #require(changedExpectation[0].fields)
        changedFirstEffect["action"] = .string("release")
        changedExpectation[0] = .object(changedFirstEffect)
        #expect(actual.effects != changedExpectation)
    }

    @Test func signed64BitTimestampsRoundTripExactly() throws {
        let value = try JSONDecoder().decode(
            AppHostValue.self,
            from: Data(#"{"type":"clock","now":9007199254740993}"#.utf8)
        )
        #expect(value["now"]?.integer == 9_007_199_254_740_993)
        let encoded = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(AppHostValue.self, from: encoded)
        #expect(decoded == value)
        let wholeDecimal = try JSONDecoder().decode(
            AppHostValue.self,
            from: Data(#"{"now":1.0}"#.utf8)
        )
        #expect(wholeDecimal["now"]?.integer == 1)
    }

    @Test func outOfRangeIntegerIsNotAcceptedAsAJsonNumber() throws {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                AppHostValue.self,
                from: Data(#"{"value":9223372036854775808}"#.utf8)
            )
        }
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                AppHostValue.self,
                from: Data(#"{"value":9223372036854775807.5}"#.utf8)
            )
        }
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                AppHostValue.self,
                from: Data(#"{"value":9007199254740992.5}"#.utf8)
            )
        }
    }

    @Test func staleAndMalformedJobResultsDoNotConsumeTheJob() throws {
        let testCase = try #require(Self.cases()["cases"]?.elements?.first { $0["id"]?.text == "messages-one-at-a-time" })
        var machine = OuroAppMachine()
        _ = machine.step(testCase["steps"]!.elements![0]["input"]!)
        let job = AppHostValue.object(
            ("id", .string("read")),
            ("kind", .string("file-read")),
            ("input", .object(("path", .string("/log"))))
        )
        _ = machine.step(.object(
            ("type", .string("reply")),
            ("generation", .integer(1)),
            ("reply", .object(("v", .integer(1)), ("jobs", .array([job]))))
        ))
        let wrongGeneration = AppHostValue.object(
            ("type", .string("job-result")),
            ("id", .string("read")),
            ("generation", .integer(2)),
            ("answer", .object(("ok", .bool(true)), ("value", .string("e30=")))),
            ("now", .integer(4))
        )
        #expect(machine.step(wrongGeneration).effects.isEmpty)
        let missingTime = AppHostValue.object(
            ("type", .string("job-result")),
            ("id", .string("read")),
            ("generation", .integer(1)),
            ("answer", .object(("ok", .bool(true)), ("value", .string("e30="))))
        )
        #expect(machine.step(missingTime).effects.isEmpty)
        var validResult = wrongGeneration.fields!
        validResult["generation"] = .integer(1)
        validResult["now"] = .integer(5)
        #expect(machine.step(.object(validResult)).effects == [
            .object(
                ("type", .string("send")),
                ("message", .object(
                    ("v", .integer(1)),
                    ("now", .integer(5)),
                    ("type", .string("answer")),
                    ("id", .string("read")),
                    ("result", .object(("ok", .bool(true)), ("value", .string("e30="))))
                ))
            ),
        ])
    }
}
