import CoreGraphics
import Testing
@testable import SimpleSTT

struct OverlayLayoutTests {
    private static let accuracy: CGFloat = 0.001
    private static let menuBarHeight: CGFloat = 32
    private static let auxiliaryWidth: CGFloat = 653
    private static let notchScreen = CGRect(x: 0, y: 0, width: 1_512, height: 982)
    private static let plainScreen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
    private static let secondaryOrigin = CGPoint(x: 1_512, y: -200)
    private static let narrowWidth: CGFloat = 200
    private static let contentWidthDelta: CGFloat = 40

    private static func visible(of screen: CGRect) -> CGRect {
        CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height - menuBarHeight)
    }

    private static func resolve(
        _ position: OverlayPosition,
        screen: CGRect,
        safeTop: CGFloat = .zero,
        left: CGFloat? = nil,
        right: CGFloat? = nil
    ) -> OverlayPlacement {
        OverlayLayout.resolve(
            position: position, screenFrame: screen, visibleFrame: visible(of: screen),
            safeAreaTop: safeTop, auxiliaryLeftWidth: left, auxiliaryRightWidth: right
        )
    }

    private static func resolve(_ position: OverlayPosition, screen: CGRect, visible: CGRect) -> OverlayPlacement {
        OverlayLayout.resolve(
            position: position, screenFrame: screen, visibleFrame: visible,
            safeAreaTop: .zero, auxiliaryLeftWidth: nil, auxiliaryRightWidth: nil
        )
    }

    private static func notch(on screen: CGRect, position: OverlayPosition = .notch) -> OverlayPlacement {
        resolve(position, screen: screen, safeTop: menuBarHeight, left: auxiliaryWidth, right: auxiliaryWidth)
    }

    @Test func notchModeOnNotchScreen() throws {
        let placement = Self.notch(on: Self.notchScreen)
        let size = try #require(placement.notchSize)
        let frame = placement.panelFrame

        #expect(placement.position == .notch)
        #expect(size.width == Self.notchScreen.width - 2 * Self.auxiliaryWidth)
        #expect(size.height == Self.menuBarHeight)
        #expect(abs(frame.midX - Self.notchScreen.midX) < Self.accuracy)
        #expect(frame.maxY == Self.notchScreen.maxY)
        #expect(frame.width == size.width + 2 * OverlayLayout.wingWidth)
    }

    @Test func notchModeWithoutNotchFallsBackToTopCenter() {
        let placement = Self.resolve(.notch, screen: Self.plainScreen)
        #expect(placement.position == .topCenter)
        #expect(placement.notchSize == nil)
    }

    @Test func notchModeWithMissingAuxiliaryAreaFallsBack() {
        let placement = Self.resolve(.notch, screen: Self.notchScreen, safeTop: Self.menuBarHeight, left: Self.auxiliaryWidth, right: nil)
        #expect(placement.position == .topCenter)
    }

    @Test func topCenterPositionIgnoresNotch() {
        let placement = Self.notch(on: Self.notchScreen, position: .topCenter)
        #expect(placement.position == .topCenter)
    }

    @Test func topCenterSitsBelowVisibleTopAndCentered() {
        let placement = Self.resolve(.topCenter, screen: Self.plainScreen)
        let frame = placement.panelFrame

        // Visible top is 1080 - 32 = 1048; capsule top is 8 below it (1040); inset is 16.
        #expect(frame.maxY == 1_056)
        #expect(frame.maxY - placement.shapeTopInset == 1_040)
        #expect(frame.width == 372)
        #expect(frame.height == 76)
        #expect(frame.minY == 980)
        #expect(frame.midX == 960)
        #expect(placement.shapeTopInset == 16)
    }

    @Test func topCenterWithHiddenMenuBarKeepsExactTopMargin() {
        let screen = Self.plainScreen
        let placement = Self.resolve(.topCenter, screen: screen, visible: screen)
        let frame = placement.panelFrame

        #expect(frame.maxY == 1_080)
        #expect(placement.shapeTopInset == 8)
        #expect(frame.maxY - placement.shapeTopInset == 1_072)
        #expect(frame.maxY - placement.shapeTopInset - OverlayLayout.capsuleSize.height == 1_028)
        #expect(frame.minY == 1_012)
        #expect(frame.height == 68)
    }

    @Test func bottomCenterWithDockSitsAboveVisibleBottom() {
        let screen = Self.plainScreen
        let visible = CGRect(x: 0, y: 80, width: screen.width, height: screen.height - 80 - Self.menuBarHeight)
        let placement = Self.resolve(.bottomCenter, screen: screen, visible: visible)
        let frame = placement.panelFrame

        #expect(placement.position == .bottomCenter)
        // Capsule bottom is 16 above the visible bottom (96); the panel extends 16 below it.
        #expect(frame.minY == 80)
        #expect(frame.maxY == 156)
        #expect(frame.width == 372)
        #expect(frame.midX == 960)
        #expect(placement.shapeTopInset == 16)
        #expect(frame.maxY - placement.shapeTopInset - OverlayLayout.capsuleSize.height == 96)
    }

    @Test func bottomCenterWithoutDockKeepsExactBottomMargin() {
        let screen = Self.plainScreen
        let placement = Self.resolve(.bottomCenter, screen: screen, visible: screen)
        let frame = placement.panelFrame

        #expect(frame.minY == 0)
        #expect(frame.maxY == 76)
        #expect(placement.shapeTopInset == 16)
        #expect(frame.maxY - placement.shapeTopInset - OverlayLayout.capsuleSize.height == 16)
    }

    @Test func bottomCenterOnSecondaryScreenWithNonZeroOrigin() {
        let screen = CGRect(origin: Self.secondaryOrigin, size: Self.plainScreen.size)
        let visible = CGRect(x: screen.minX, y: screen.minY + 80, width: screen.width, height: screen.height - 80)
        let frame = Self.resolve(.bottomCenter, screen: screen, visible: visible).panelFrame

        // Visible bottom is -120; capsule bottom -104; panel spans -120...-44.
        #expect(frame.midX == 2_472)
        #expect(frame.minY == -120)
        #expect(frame.maxY == -44)
        #expect(screen.contains(frame))
    }

    @Test func notchCentersOnNotchWithUnequalAuxiliaryWidths() throws {
        let screen = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        let placement = Self.resolve(.notch, screen: screen, safeTop: 30, left: 400, right: 450)
        let size = try #require(placement.notchSize)

        // Notch spans x 500...650, center 575; screen center would be 600.
        #expect(size == CGSize(width: 150, height: 30))
        #expect(placement.panelFrame.midX == 575)
        #expect(placement.panelFrame.minX == 380)
        #expect(placement.panelFrame.width == 390)
        #expect(placement.panelFrame.maxY == 750)
        #expect(placement.shapeTopInset == 0)
    }

    @Test func secondaryScreenWithNonZeroOrigin() {
        let screen = CGRect(origin: Self.secondaryOrigin, size: Self.plainScreen.size)
        let topCenter = Self.resolve(.topCenter, screen: screen).panelFrame
        let notch = Self.notch(on: CGRect(origin: Self.secondaryOrigin, size: Self.notchScreen.size)).panelFrame

        #expect(abs(topCenter.midX - screen.midX) < Self.accuracy)
        // Visible top is -200 + 1048 = 848; capsule top 840; panel top one 16 inset above.
        #expect(topCenter.maxY == 856)
        #expect(screen.contains(topCenter))
        #expect(notch.maxY == Self.secondaryOrigin.y + Self.notchScreen.height)
        #expect(abs(notch.midX - (Self.secondaryOrigin.x + Self.notchScreen.width / 2)) < Self.accuracy)
    }

    @Test(arguments: [OverlayPosition.notch, .topCenter, .bottomCenter])
    func narrowScreenKeepsFrameInside(position: OverlayPosition) {
        let screen = CGRect(x: Self.secondaryOrigin.x, y: Self.secondaryOrigin.y, width: Self.narrowWidth, height: Self.plainScreen.height)
        let placement = Self.resolve(position, screen: screen, safeTop: Self.menuBarHeight, left: Self.narrowWidth / 4, right: Self.narrowWidth / 4)

        #expect(screen.contains(placement.panelFrame))
    }

    @Test func activeNotchShapeKeepsWingsAndNotchHeight() throws {
        let placement = Self.notch(on: Self.notchScreen)
        let notch = try #require(placement.notchSize)
        let size = OverlayLayout.shapeSize(in: placement, style: .active)

        #expect(size.width == placement.panelFrame.width)
        #expect(size.height == notch.height)
    }

    @Test(arguments: [false, true])
    func noWingNotchShapeWidthFollowsContentClampedBetweenNotchAndPanel(isFailure: Bool) {
        let placement = Self.resolve(.notch, screen: Self.notchScreen, safeTop: 32, left: 663.5, right: 663.5)
        let makeStyle: (CGFloat) -> OverlayShapeStyle = { width in
            isFailure ? .failure(contentWidth: width) : .status(contentWidth: width)
        }

        let narrower = OverlayLayout.shapeSize(in: placement, style: makeStyle(120))
        #expect(narrower == CGSize(width: 185, height: 58))

        let between = OverlayLayout.shapeSize(in: placement, style: makeStyle(300))
        #expect(between == CGSize(width: 300, height: 58))

        let wider = OverlayLayout.shapeSize(in: placement, style: makeStyle(500))
        #expect(wider == CGSize(width: 425, height: 58))
    }

    @Test func capsuleShapeExpandsOnlyForFailure() {
        let placement = Self.resolve(.topCenter, screen: Self.plainScreen)
        let active = OverlayLayout.shapeSize(in: placement, style: .active)
        let status = OverlayLayout.shapeSize(in: placement, style: .status(contentWidth: placement.panelFrame.width))
        let failure = OverlayLayout.shapeSize(in: placement, style: .failure(contentWidth: .zero))

        #expect(active == status)
        #expect(active.width == OverlayLayout.capsuleCompactWidth)
        #expect(active == CGSize(width: 220, height: 44))
        #expect(status == CGSize(width: 220, height: 44))
        #expect(failure == CGSize(width: 340, height: 44))
    }

    @Test func shapeFitsInsidePanel() {
        let placements = [
            Self.notch(on: Self.notchScreen),
            Self.resolve(.topCenter, screen: Self.plainScreen),
            Self.resolve(.bottomCenter, screen: Self.plainScreen)
        ]
        for placement in placements {
            let overflowWidth = placement.panelFrame.width + Self.contentWidthDelta
            let styles: [OverlayShapeStyle] = [
                .active,
                .status(contentWidth: .zero),
                .status(contentWidth: overflowWidth),
                .failure(contentWidth: overflowWidth),
            ]
            for style in styles {
                let size = OverlayLayout.shapeSize(in: placement, style: style)
                #expect(size.width <= placement.panelFrame.width)
                #expect(size.height <= placement.panelFrame.height)
            }
        }
    }
}
