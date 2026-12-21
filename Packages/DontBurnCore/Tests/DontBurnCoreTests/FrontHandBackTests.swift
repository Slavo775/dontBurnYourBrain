@testable import DontBurnCore
import Testing

/// Settings or the main window, on screen.
private let toWorkIn = FrontHandBack.Window(canBecomeMain: true, isVisible: true, isSheet: false)
/// The compact panel, the command bar, the session switcher or the menu bar item's window.
private let panel = FrontHandBack.Window(canBecomeMain: false, isVisible: true, isSheet: false)
/// Settings or the main window, minimized.
private let minimized = FrontHandBack.Window(canBecomeMain: true, isVisible: false, isSheet: false)
/// A sheet on a window, even one that could become main by itself.
private let sheet = FrontHandBack.Window(canBecomeMain: true, isVisible: true, isSheet: true)

struct FrontHandBackTests {
    @Test(arguments: [[], [panel], [minimized], [sheet], [panel, minimized, sheet]] as [[FrontHandBack.Window]])
    func `the last window to work in closing while the app is active gives the front back`(
        others: [FrontHandBack.Window],
    ) {
        #expect(FrontHandBack.isDue(closing: toWorkIn, others: others, isAppActive: true))
    }

    @Test(arguments: [toWorkIn, panel, minimized, sheet])
    func `a window closing while the app is not active gives nothing back`(closing: FrontHandBack.Window) {
        #expect(!FrontHandBack.isDue(closing: closing, others: [], isAppActive: false))
    }

    @Test(arguments: [[toWorkIn], [panel, toWorkIn], [toWorkIn, sheet], [minimized, panel, toWorkIn]]
        as [[FrontHandBack.Window]])
    func `another window to work in that stays open keeps the front, wherever it is among the others`(
        others: [FrontHandBack.Window],
    ) {
        #expect(!FrontHandBack.isDue(closing: toWorkIn, others: others, isAppActive: true))
    }

    @Test(arguments: [
        panel, minimized, sheet, FrontHandBack.Window(canBecomeMain: false, isVisible: false, isSheet: true),
    ])
    func `a panel, a sheet or a window off screen closing gives nothing back, even as the last window`(
        closing: FrontHandBack.Window,
    ) {
        #expect(!FrontHandBack.isDue(closing: closing, others: [], isAppActive: true))
    }

    @Test func `closing Settings with the main window open keeps the front, closing the main window gives it back`() {
        let settings = toWorkIn
        let mainWindow = toWorkIn
        #expect(!FrontHandBack.isDue(closing: settings, others: [mainWindow, panel], isAppActive: true))
        #expect(FrontHandBack.isDue(closing: mainWindow, others: [panel], isAppActive: true))
    }

    @Test func `closing the main window with Settings open keeps the front, closing Settings gives it back`() {
        let settings = toWorkIn
        let mainWindow = toWorkIn
        #expect(!FrontHandBack.isDue(closing: mainWindow, others: [panel, settings], isAppActive: true))
        #expect(FrontHandBack.isDue(closing: settings, others: [panel], isAppActive: true))
    }
}
