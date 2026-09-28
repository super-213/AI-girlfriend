import Foundation
import Testing
@testable import 看板娘

struct MatchaDandanCharacterTests {
    @Test
    func providesAnAnimationForEveryActivityState() {
        #expect(Set(matchaDandan.assetsByState.keys) == Set(PetActivityState.allCases))
        #expect(matchaDandan.assetsByState.values.allSatisfy { $0.count == 1 })
        #expect(matchaDandan.interactionAssets.count == 1)
        #expect(matchaDandan.interactionAssets.first?.loop == false)
    }

    @Test
    func usesUniqueBundledGifAssets() {
        let assets = matchaDandan.assetsByState.values.flatMap { $0 }
            + matchaDandan.interactionAssets

        #expect(Set(assets.map(\.id)).count == assets.count)
        #expect(Set(assets.map(\.location)).count == assets.count)
        #expect(assets.allSatisfy { $0.type == .gif })
        #expect(assets.allSatisfy { !$0.location.hasPrefix("/") })
    }

    @Test
    func builtInReplacementChangesOnlyOneAssetAndPersists() {
        let suite = "BuiltInAssetOverridesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let original = matchaDandan.assetsByState[.thinking]!.first!
        let replacement = PetAnimationAsset(
            id: original.id,
            location: "/tmp/replacement.gif",
            type: .gif,
            loop: original.loop
        )
        BuiltInAssetOverrides.save([original.id: replacement], defaults: defaults)
        let updated = BuiltInAssetOverrides.applying(BuiltInAssetOverrides.load(defaults: defaults), to: matchaDandan)

        #expect(updated.assetsByState[.thinking]?.first?.location == replacement.location)
        #expect(updated.assetsByState[.idle] == matchaDandan.assetsByState[.idle])
        #expect(updated.interactionAssets == matchaDandan.interactionAssets)
        #expect(matchaDandan.assetsByState[.thinking]?.first?.location == original.location)
    }
}
