// SPDX-License-Identifier: CPAL-1.0
// Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
//
// The contents of this file are subject to the Common Public Attribution License
// Version 1.0 (the "License"); you may not use this file except in compliance
// with the License. You may obtain a copy of the License at
// https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
// Public License Version 1.1 but Sections 14 and 15 have been added to cover use
// of software over a computer network and provide for limited attribution for
// the Original Developer. In addition, Exhibit A has been modified to be
// consistent with Exhibit B.
//
// Software distributed under the License is distributed on an "AS IS" basis,
// WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
// the specific language governing rights and limitations under the License.
//
// The Original Code is MacAutomate.
// The Initial Developer of the Original Code is Daniel Cook (cook0001).
// Commercial dual-licensing is available at https://patchcraft.dev/licensing/.

import AppKit
import PowerAutomateCore
import SwiftUI

@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    private init() {}

    func applyAppearance(mode: String) {
        switch mode {
        case "Light": NSApp.appearance = NSAppearance(named: .aqua)
        case "Dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}

@MainActor
enum PADTheme {
    static let brandBlue = dynamicColor(lightHex: "#0066CC", darkHex: "#4DA3FF")
    static let brandLightBlue = dynamicColor(lightHex: "#0066CC", lightAlpha: 0.10, darkHex: "#4DA3FF", darkAlpha: 0.16)

    static let surfacePrimary = Color(nsColor: .windowBackgroundColor)
    static let surfaceSecondary = Color(nsColor: .controlBackgroundColor)
    static let borderSubtle = Color(nsColor: .separatorColor)

    static let variableChipBg = dynamicColor(lightHex: "#0066CC", lightAlpha: 0.11, darkHex: "#4DA3FF", darkAlpha: 0.20)
    static let variableChipText = dynamicColor(lightHex: "#004E9E", darkHex: "#79BAFF")

    static let runningHighlight = dynamicColor(lightHex: "#D97706", lightAlpha: 0.18, darkHex: "#F59E0B", darkAlpha: 0.20)
    static let warningAmber = dynamicColor(lightHex: "#B45309", darkHex: "#FBBF24")
    static let errorRed = dynamicColor(lightHex: "#C92A2A", darkHex: "#F87171")
    static let successGreen = dynamicColor(lightHex: "#15803D", darkHex: "#34D399")

    private static func dynamicColor(
        lightHex: String,
        lightAlpha: CGFloat = 1.0,
        darkHex: String,
        darkAlpha: CGFloat = 1.0
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? darkHex : lightHex).withAlphaComponent(isDark ? darkAlpha : lightAlpha)
        })
    }
}

extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}

extension Color {
    init(hex: String) {
        self.init(nsColor: NSColor(hex: hex))
    }
}

/// Flat geometric Mac Automate emblem built to scale crisply from 16px to 1024px.
struct PowerAutomateLogoView: View {
    var size: CGFloat = 24

    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height)
            let inset = s * 0.04
            let rect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
            let bgPath = Path(roundedRect: rect, cornerRadius: s * 0.22)

            ctx.fill(bgPath, with: .color(Color(hex: "#0066CC")))

            // Back geometric chevron (subtle translucent layer)
            var back = Path()
            back.move(to: CGPoint(x: s * 0.24, y: s * 0.28))
            back.addLine(to: CGPoint(x: s * 0.44, y: s * 0.28))
            back.addLine(to: CGPoint(x: s * 0.62, y: s * 0.50))
            back.addLine(to: CGPoint(x: s * 0.44, y: s * 0.72))
            back.addLine(to: CGPoint(x: s * 0.24, y: s * 0.72))
            back.addLine(to: CGPoint(x: s * 0.42, y: s * 0.50))
            back.closeSubpath()
            ctx.fill(back, with: .color(.white.opacity(0.45)))

            // Forward geometric flow chevron (crisp solid white)
            var front = Path()
            front.move(to: CGPoint(x: s * 0.42, y: s * 0.28))
            front.addLine(to: CGPoint(x: s * 0.60, y: s * 0.28))
            front.addLine(to: CGPoint(x: s * 0.78, y: s * 0.50))
            front.addLine(to: CGPoint(x: s * 0.60, y: s * 0.72))
            front.addLine(to: CGPoint(x: s * 0.42, y: s * 0.72))
            front.addLine(to: CGPoint(x: s * 0.60, y: s * 0.50))
            front.closeSubpath()
            ctx.fill(front, with: .color(.white))
        }
        .frame(width: size, height: size)
    }
}

enum MenuBarIconFactory {
    static func makeStatusImage(isRunning: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.setShouldAntialias(true)
            let s = rect.width

            cg.setFillColor(NSColor.labelColor.cgColor)
            cg.setStrokeColor(NSColor.labelColor.cgColor)

            // Back chevron outline
            let back = CGMutablePath()
            back.move(to: CGPoint(x: s * 0.14, y: s * 0.78))
            back.addLine(to: CGPoint(x: s * 0.34, y: s * 0.78))
            back.addLine(to: CGPoint(x: s * 0.54, y: s * 0.50))
            back.addLine(to: CGPoint(x: s * 0.34, y: s * 0.22))
            back.addLine(to: CGPoint(x: s * 0.14, y: s * 0.22))
            back.addLine(to: CGPoint(x: s * 0.34, y: s * 0.50))
            back.closeSubpath()
            cg.setAlpha(0.45)
            cg.addPath(back)
            cg.fillPath()

            // Front chevron solid
            let front = CGMutablePath()
            front.move(to: CGPoint(x: s * 0.42, y: s * 0.78))
            front.addLine(to: CGPoint(x: s * 0.62, y: s * 0.78))
            front.addLine(to: CGPoint(x: s * 0.84, y: s * 0.50))
            front.addLine(to: CGPoint(x: s * 0.62, y: s * 0.22))
            front.addLine(to: CGPoint(x: s * 0.42, y: s * 0.22))
            front.addLine(to: CGPoint(x: s * 0.64, y: s * 0.50))
            front.closeSubpath()
            cg.setAlpha(1.0)
            cg.addPath(front)
            cg.fillPath()

            if isRunning {
                cg.fillEllipse(in: CGRect(x: s - 4.2, y: 1.0, width: 3.6, height: 3.6))
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

struct CategoryBadgeView: View {
    let category: ActionCategory
    var size: CGFloat = 20

    private var usesAccent: Bool {
        switch category {
        case .variables, .conditionals, .loops, .flowControl, .runFlow:
            return true
        default:
            return false
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4.5)
                .fill(usesAccent ? PADTheme.brandLightBlue : Color.primary.opacity(0.06))
                .frame(width: size, height: size)
            Image(systemName: category.symbolName)
                .font(.system(size: size * 0.52, weight: .medium))
                .foregroundStyle(usesAccent ? PADTheme.brandBlue : Color.secondary)
        }
    }
}

struct HighlightedStepText: View {
    let sentence: String
    let isComment: Bool
    let isDisabled: Bool

    private static let tokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"%[A-Za-z_'\[\{\(][^%\n]*%"#
    )

    var body: some View {
        Text(attributedSentence)
            .font(.system(size: 12.5, design: isComment ? .monospaced : .default))
            .opacity(isDisabled ? 0.48 : 1.0)
            .lineLimit(2)
            .truncationMode(.tail)
    }

    private var attributedSentence: AttributedString {
        if isComment {
            var part = AttributedString(sentence)
            part.foregroundColor = .secondary
            return part
        }

        guard let regex = Self.tokenRegex else {
            return AttributedString(sentence)
        }
        var result = AttributedString()
        let ns = sentence as NSString
        let matches = regex.matches(in: sentence, range: NSRange(location: 0, length: ns.length))
        var cursor = 0
        for m in matches {
            let candidate = ns.substring(with: m.range)
            // Avoid falsely highlighting across prose like "50%, 60%"
            let inner = String(candidate.dropFirst().dropLast())
            if inner.first?.isWhitespace == true || inner.last?.isWhitespace == true {
                continue
            }
            if m.range.location > cursor {
                let plain = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                result.append(AttributedString(plain))
            }
            var attrVar = AttributedString(candidate)
            attrVar.foregroundColor = PADTheme.variableChipText
            attrVar.backgroundColor = PADTheme.variableChipBg
            attrVar.font = .system(size: 12, weight: .semibold, design: .monospaced)
            result.append(attrVar)
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            result.append(AttributedString(ns.substring(from: cursor)))
        }
        return result
    }
}
