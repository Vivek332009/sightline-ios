import Testing
@testable import VivekcamCore

@Test func packageLoadsVersion() {
    #expect(VivekcamCoreInfo.version == "1.0.0")
}
