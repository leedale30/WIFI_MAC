import Testing
@testable import WiFiDomain

struct ArchitectureBoundariesTests {
    @Test
    func boundaryRulesCoverCoreTransitions() {
        #expect(ArchitectureBoundaries.hardRules.count == 4)
        #expect(ArchitectureBoundaries.hardRules.contains { $0.producer == .acquisition && $0.consumer == .analysis })
        #expect(ArchitectureBoundaries.hardRules.contains { $0.producer == .analysis && $0.consumer == .presentation })
    }

    @Test
    func bandDerivesFromChannel() {
        #expect(WiFiBand.from(channel: 1) == .band2GHz)
        #expect(WiFiBand.from(channel: 149) == .band5GHz)
        #expect(WiFiBand.from(channel: nil) == nil)
    }
}
