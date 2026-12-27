import DontBurnCore
import Testing

/// This app's own address, which any program can open.
struct AppAddressTests {
    private let release = "io.github.slavo775.dontburn"
    private let dev = "io.github.slavo775.dontburn.dev"

    @Test func `each build has a scheme of its own, from its bundle identifier`() {
        #expect(AppAddress.scheme(ofBundle: release) == "dontburn")
        #expect(AppAddress.scheme(ofBundle: dev) == "dontburn-dev")
        #expect(AppAddress.scheme(ofBundle: "io.github.slavo775") == nil)
        #expect(AppAddress.scheme(ofBundle: "io.github.slavo775.") == nil)
        #expect(AppAddress.scheme(ofBundle: "") == nil)
    }

    @Test func `only the one address shows the window`() {
        #expect(AppAddress.asksForWindow("dontburn://open", bundleIdentifier: release))
        #expect(AppAddress.asksForWindow("dontburn://open/", bundleIdentifier: release))
        #expect(AppAddress.asksForWindow("dontburn-dev://open", bundleIdentifier: dev))
    }

    @Test(arguments: [
        "dontburn-dev://open", "dontburn:open", "dontburn://", "dontburn://open?start=acme", "dontburn://open#x",
        "dontburn://open/start", "dontburn://start", "dontburn://user@open", "dontburn://open:80", " dontburn://open",
        "dontburn://open\n", "https://open", "",
    ])
    func `anything else does nothing`(text: String) {
        #expect(!AppAddress.asksForWindow(text, bundleIdentifier: release))
    }
}
