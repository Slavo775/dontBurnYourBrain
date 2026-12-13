import DontBurnCore
import Testing

private let terminal: Int32 = 501
private let secondTerminal: Int32 = 502
private let otherApp: Int32 = 777

/// A window numbered `number` of `processID`, a normal window unless `layer` says otherwise.
private func window(_ number: Int, of processID: Int32 = terminal, layer: Int = 0) -> ScreenWindow {
    ScreenWindow(number: number, processID: processID, layer: layer)
}

/// What was on screen before Terminal's first script: another app's window and the menu bar.
private let before = [window(10, of: otherApp), window(1, of: otherApp, layer: 25)]

@Test func `a Terminal window that came on screen since is Terminal's own Space change`() {
    let after = [window(40), window(1, of: otherApp, layer: 25)]

    #expect(after.showsNewWindow(of: [terminal], since: before))
}

@Test func `the same windows as before show no new window`() {
    #expect(!before.showsNewWindow(of: [terminal], since: before))

    let withTerminal = before + [window(40)]
    #expect(!withTerminal.showsNewWindow(of: [terminal], since: withTerminal))
}

@Test func `a Terminal window on screen all along, as on another display, says nothing about the change`() {
    let earlier = before + [window(40)]
    let afterSwipe = [window(11, of: otherApp), window(40)]

    #expect(!afterSwipe.showsNewWindow(of: [terminal], since: earlier))
}

@Test func `a Terminal window that is gone afterwards is no new window`() {
    let earlier = before + [window(40)]

    #expect(!before.showsNewWindow(of: [terminal], since: earlier))
}

@Test func `a new window of another app is no move of Terminal's`() {
    let after = [window(11, of: otherApp), window(12, of: otherApp)]

    #expect(!after.showsNewWindow(of: [terminal], since: before))
}

@Test(arguments: [-20, 3, 8, 25, 101, 2_147_483_631])
func `only a normal window counts, never a Terminal panel, menu or other layer`(layer: Int) {
    let after = before + [window(40, layer: layer)]

    #expect(!after.showsNewWindow(of: [terminal], since: before))
}

@Test func `no Terminal process means no Terminal window, whatever is on screen`() {
    let after = [window(40), window(41, of: otherApp)]

    #expect(!after.showsNewWindow(of: [], since: before))
    #expect(!after.showsNewWindow(of: [], since: []))
}

@Test func `with nothing on screen before, a Terminal window after is new`() {
    #expect([window(40)].showsNewWindow(of: [terminal], since: []))
    #expect(![ScreenWindow]().showsNewWindow(of: [terminal], since: []))
}

@Test func `a new window of any of Terminal's processes counts`() {
    let earlier = before + [window(40)]
    let after = [window(40), window(50, of: secondTerminal)]

    #expect(after.showsNewWindow(of: [terminal, secondTerminal], since: earlier))
    #expect(!after.showsNewWindow(of: [terminal], since: earlier))
}

@Test func `one new Terminal window among old ones counts, and a number is matched only within Terminal`() {
    let earlier = before + [window(40), window(41)]
    let after = [window(40), window(41), window(42)]
    #expect(after.showsNewWindow(of: [terminal], since: earlier))

    // Window 10 was another app's before, so Terminal's window 10 is new.
    #expect([window(10)].showsNewWindow(of: [terminal], since: before))
}

@Test func `a Terminal window that was at another layer before and is normal now counts as new`() {
    let earlier = before + [window(40, layer: 3)]

    #expect([window(40)].showsNewWindow(of: [terminal], since: earlier))
}
