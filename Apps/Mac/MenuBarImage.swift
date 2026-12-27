import AppKit
import DontBurnCore
import SwiftUI

/// Draws a ``MenuBarLabel`` as the item's image.
///
/// One image keeps the dot, the name and the digits together, in tabular
/// figures that keep the item's width steady as the digits change. (Under
/// `MenuBarExtra`, a `Text` label lost its font, so an image was the only
/// way.) A template image is drawn in one color, which would lose the
/// workspace's dot, so this image is not a template.
/// Instead it is drawn by a handler that runs each time the item is drawn,
/// under the menu bar's own appearance: the text and the outline take the
/// label color of that appearance, and the dot the workspace color's light or
/// dark value, on every display.
///
/// Sizes follow the prototype's menu bar tiles: a 10 pt dot, 6 pt to the
/// text, and text at weight 500.
enum MenuBarImage {
    private static var font: NSFont {
        .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .medium)
    }

    private static let dotDiameter: CGFloat = 10
    private static let gap: CGFloat = 6
    private static let cupPointSize: CGFloat = 11
    /// The widest a name may be drawn. Sixteen characters fit in ordinary
    /// letters, and a name of wide letters is cut here, so the item never
    /// crowds the menu bar on a notched display.
    private static let maximumNameWidth: CGFloat = 116

    /// "DEV" after the label in the Dev build, so it is never taken for the
    /// daily copy. Small and in the secondary color, so the item stays narrow.
    private static let marker: String? = BuildInfo.current.variant == .dev ? String(localized: "DEV") : nil
    private static var markerFont: NSFont {
        .systemFont(ofSize: 9, weight: .bold)
    }

    private static let markerGap: CGFloat = 4

    /// The amber badge with the number of waiting sessions, after the
    /// prototype's `m-badge`: 16 pt high and at least as wide, 4 pt on either
    /// side of the digits, 10 pt bold, 6 pt after the label. The `warn` token
    /// with the `surface` token's ink, in the menu bar's appearance.
    private static let badgeHeight: CGFloat = 16
    private static let badgeInset: CGFloat = 4
    private static let badgeFill = NSColor(light: 0x9A5B00, dark: 0xE2B25A)
    private static let badgeInk = NSColor(light: 0xFFFFFF, dark: 0x18201D)
    private static var badgeFont: NSFont {
        .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
    }

    /// The badge's width with the gap before it, or 0 without a badge.
    private static func badgeWidth(_ digits: String) -> CGFloat {
        guard !digits.isEmpty else { return 0 }
        let textWidth = (digits as NSString).size(withAttributes: [.font: badgeFont]).width
        return gap + max(badgeHeight, ceil(textWidth) + 2 * badgeInset)
    }

    /// Draws the badge with `digits` `gap` after `left`, centered in `height`.
    private static func drawBadge(_ digits: String, after left: CGFloat, height: CGFloat) {
        guard !digits.isEmpty else { return }
        let rect = NSRect(
            x: left + gap, y: (height - badgeHeight) / 2, width: badgeWidth(digits) - gap, height: badgeHeight,
        )
        badgeFill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: badgeHeight / 2, yRadius: badgeHeight / 2).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: badgeInk]
        let size = (digits as NSString).size(withAttributes: attributes)
        (digits as NSString).draw(
            at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes,
        )
    }

    /// The marker's width with the gap before it, or 0 without a marker.
    private static var markerWidth: CGFloat {
        guard let marker else { return 0 }
        return markerGap + (marker as NSString).size(withAttributes: [.font: markerFont]).width
    }

    /// Draws the marker `markerGap` after `left`, centered in `height`.
    private static func drawMarker(after left: CGFloat, height: CGFloat) {
        guard let marker else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: markerFont, .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let size = (marker as NSString).size(withAttributes: attributes)
        let origin = NSPoint(x: left + markerGap, y: (height - size.height) / 2)
        (marker as NSString).draw(at: origin, withAttributes: attributes)
    }

    private enum Symbol {
        case dot(WorkspaceColor)
        /// The outline dot, in the label color, or in a workspace's color for a planned block that is due.
        case outline(WorkspaceColor?)
        case cup
        /// The day off: a door with an arrow out, as the prototype's `i-away`.
        case away

        /// The symbol drawn for it, or `nil` for a dot drawn by hand.
        var glyphName: String? {
            switch self {
            // The prototype's cup is drawn in outline, with steam above it.
            case .cup: "cup.and.heat.waves"
            case .away: awaySymbol
            case .dot, .outline: nil
            }
        }
    }

    /// The symbol named `name` at the cup's size, in black, to be tinted.
    private static func glyph(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: cupPointSize, weight: .medium))
    }

    /// The item's image for `label`, with the badge while `needsYou` sessions wait.
    static func image(for label: MenuBarLabel, needsYou: Int = 0) -> NSImage {
        let font = font
        let parts = parts(of: label, font: font)
        let digits = needsYou > 0 ? "\(needsYou)" : ""
        let symbol = parts.symbol, text = parts.text
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let textSize = text.isEmpty ? .zero : (text as NSString).size(withAttributes: attributes)
        let symbolImage = symbol.glyphName.flatMap(glyph)
        let symbolSize = symbolImage?.size ?? NSSize(width: dotDiameter, height: dotDiameter)
        let height = ceil(max(textSize.height, symbolSize.height, digits.isEmpty ? 0 : badgeHeight))
        let labelWidth = symbolSize.width + (text.isEmpty ? 0 : gap + textSize.width)
        let badgedWidth = labelWidth + badgeWidth(digits)
        let width = ceil(badgedWidth + markerWidth)

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            // Resolved here, while the item is drawn, so it follows the menu bar.
            let ink = NSColor.labelColor
            let symbolRect = NSRect(
                x: 0, y: (height - symbolSize.height) / 2,
                width: symbolSize.width, height: symbolSize.height,
            )
            switch symbol {
            case let .dot(color):
                color.nsColor.setFill()
                NSBezierPath(ovalIn: symbolRect).fill()
            case let .outline(color):
                (color?.nsColor ?? ink).setStroke()
                let path = NSBezierPath(ovalIn: symbolRect.insetBy(dx: 0.75, dy: 0.75))
                path.lineWidth = 1.5
                path.stroke()
            case .cup, .away:
                // The symbol is drawn in black, then tinted where it has ink.
                symbolImage?.draw(in: symbolRect)
                ink.setFill()
                symbolRect.fill(using: .sourceAtop)
            }
            if !text.isEmpty {
                var textAttributes = attributes
                textAttributes[.foregroundColor] = ink
                (text as NSString).draw(
                    at: NSPoint(x: symbolSize.width + gap, y: (height - textSize.height) / 2),
                    withAttributes: textAttributes,
                )
            }
            drawBadge(digits, after: labelWidth, height: height)
            drawMarker(after: badgedWidth, height: height)
            return true
        }
        // What VoiceOver reads, since the image is all the item shows.
        image.accessibilityDescription = spoken(parts.spoken, needsYou: needsYou)
        return image
    }

    /// `label` read aloud, then the waiting sessions, such as "Acme 1:23, 1
    /// session needs you", and the Dev build's words last.
    private static func spoken(_ label: String, needsYou: Int) -> String {
        let waiting = String(localized: "\(needsYou) sessions need you")
        let spoken = needsYou > 0 ? String(localized: "\(label), \(waiting)") : label
        return marker == nil ? spoken : String(localized: "\(spoken), Dev build")
    }

    /// The symbol, the text shown, and the text VoiceOver reads.
    private struct Parts {
        let symbol: Symbol
        let text: String
        let spoken: String

        init(_ symbol: Symbol, _ text: String, _ spoken: String) {
            self.symbol = symbol
            self.text = text
            self.spoken = spoken
        }
    }

    private static func parts(of label: MenuBarLabel, font: NSFont) -> Parts {
        switch label {
        case let .running(name, color, time):
            let shown = fitted(name, font: font)
            return Parts(
                .dot(color),
                shown.isEmpty ? time : "\(shown) \(time)",
                name.isEmpty ? time : "\(name) \(time)",
            )
        case let .paused(name, color):
            let shown = fitted(name, font: font)
            return Parts(
                .dot(color),
                shown.isEmpty ? String(localized: "paused") : String(localized: "\(shown), paused"),
                name.isEmpty ? String(localized: "paused") : String(localized: "\(name), paused"),
            )
        case let .onBreak(time?):
            return Parts(.cup, time, String(localized: "On a break, \(time) left"))
        case .onBreak(nil):
            return Parts(.cup, "", String(localized: "On a break"))
        case let .idle(untracked?):
            return Parts(.outline(nil), untracked, String(localized: "Nothing running, \(untracked) untracked"))
        case .idle(nil):
            return Parts(.outline(nil), "", String(localized: "Nothing running"))
        case let .due(name, color):
            let shown = fitted(name, font: font)
            // A workspace may have a blank name, and the text then names none.
            return Parts(
                .outline(color),
                shown.isEmpty ? String(localized: "Block due") : String(
                    localized: "\(shown) due",
                    comment: "The menu bar item while a planned block is due and nothing runs: its workspace's name.",
                ),
                name.isEmpty ? String(localized: "Planned block is due") : String(localized: "\(name) block is due"),
            )
        case .dayOff:
            return Parts(.away, String(localized: "Off"), String(localized: "Day off, no reminders today"))
        }
    }

    /// `name` cut at the end until it fits ``maximumNameWidth``.
    private static func fitted(_ name: String, font: NSFont) -> String {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        func width(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: attributes).width
        }
        guard width(name) > maximumNameWidth else { return name }
        var kept = name.hasSuffix("…") ? String(name.dropLast()) : name
        while !kept.isEmpty, width(kept + "…") > maximumNameWidth {
            kept = String(kept.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return kept + "…"
    }
}

#if DEBUG
#Preview {
    VStack(alignment: .leading) {
        Image(nsImage: MenuBarImage.image(for: .running(name: "Acme", color: .teal, time: "1:24")))
        Image(nsImage: MenuBarImage.image(for: .running(name: "Globex", color: .indigo, time: "4:59")))
        Image(nsImage: MenuBarImage.image(for: .paused(name: "Personal", color: .ochre)))
        Image(nsImage: MenuBarImage.image(for: .onBreak(time: "4:12")))
        Image(nsImage: MenuBarImage.image(for: .onBreak(time: "12:30")))
        Image(nsImage: MenuBarImage.image(for: .idle(untracked: nil)))
        Image(nsImage: MenuBarImage.image(for: .idle(untracked: "0:15")))
        Image(nsImage: MenuBarImage.image(for: .dayOff))
        Image(nsImage: MenuBarImage.image(for: .due(name: "Globex", color: .indigo)))
        Image(nsImage: MenuBarImage.image(for: .due(name: "", color: .teal)))
        Image(nsImage: MenuBarImage.image(for: .running(name: "Acme", color: .teal, time: "1:23"), needsYou: 1))
        Image(nsImage: MenuBarImage.image(for: .idle(untracked: nil), needsYou: 12))
    }
    .padding()
}
#endif
