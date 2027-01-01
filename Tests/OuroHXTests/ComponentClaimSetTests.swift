import OuroHXTesting
import Testing

/// The HX component claims vendored from ouro-ui-core (`components.claims.json`, pinned in core-provenance.json) load.
/// `ClaimCoverageTests` holds each to a test.
@Suite struct ComponentClaimSetTests {
    @Test func theVendoredSetLoads() throws {
        let set = try OuroHXClaims.components()
        let touch = try #require(set.claim("target.touch"))
        #expect(touch.tier == .must)
        #expect(Set(touch.appliesTo).isSuperset(of: ["button", "empty", "alert", "sheet", "toast", "text-field", "segmented-control", "checkbox", "sync-status"]))
        #expect(set.claim("content.holds-still")?.appliesTo == ["immersive-controls"])
        #expect(touch.checks["apple"]?.isEmpty == false)
        #expect(set.claim("announce.urgency")?.tier == .should)
    }
}
