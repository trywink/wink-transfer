#if canImport(Darwin)
import Foundation
import Testing

/// Apple reads this file from the built app: https://developer.apple.com/documentation/bundleresources/privacy-manifest-files
@Test func theBuiltPackageCarriesItsPrivacyManifest() throws {
    let products = Bundle.module.bundleURL.deletingLastPathComponent()
    let bundle = try #require(Bundle(url: products.appendingPathComponent("WinkTransfer_WinkTransfer.bundle")))
    let file = try #require(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
    let manifest = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
    #expect(manifest["NSPrivacyTracking"] as? Bool == false)
    #expect((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
    let uses = try #require(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
    #expect(uses.count == 1)
    #expect(uses.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategoryFileTimestamp")
    #expect(uses.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["C617.1", "3B52.1"])
}
#endif
