import Testing
import UIKit
@testable import WMFComponents

@MainActor
@Suite
struct CapsuleButtonStyleTests {

    @Test
    func anOutlinedButtonHasNoFillAndABorderInTheLinkColor() {
        let theme = WMFTheme.light
        let colors = CapsuleButtonStyle(kind: .outlined, theme: theme).colors

        #expect(colors.foreground == theme.link)
        #expect(colors.background == .clear)
        #expect(colors.border == theme.link)
    }

    @Test
    func anOutlinedButtonDrawsItsBorderInTheForcedTextColor() {
        let colors = CapsuleButtonStyle(kind: .outlined, theme: .light, forceForegroundColor: WMFColor.white).colors

        #expect(colors.foreground == WMFColor.white)
        #expect(colors.border == WMFColor.white)
    }

    @Test
    func theOtherKindsHaveNoBorder() {
        for kind in [WMFButtonStyleKind.primary, .neutral, .quiet, .glass] {
            #expect(CapsuleButtonStyle(kind: kind, theme: .light).colors.border == nil)
        }
    }

    @Test
    func theOtherKindsKeepTheirColors() {
        let theme = WMFTheme.light

        #expect(CapsuleButtonStyle(kind: .primary, theme: theme).colors == .init(foreground: theme.paperBackground, background: theme.link, border: nil))
        #expect(CapsuleButtonStyle(kind: .neutral, theme: theme).colors == .init(foreground: theme.link, background: theme.baseBackground, border: nil))
        #expect(CapsuleButtonStyle(kind: .quiet, theme: theme).colors == .init(foreground: theme.link, background: .clear, border: nil))
    }
}
