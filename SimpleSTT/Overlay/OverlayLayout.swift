import CoreGraphics

struct OverlayPlacement: Equatable, Sendable {
    let position: OverlayPosition
    let panelFrame: CGRect
    let notchSize: CGSize?
    let shapeTopInset: CGFloat
}

enum OverlayLayout {
    static let wingWidth: CGFloat = 120
    static let notchMessageRowHeight: CGFloat = 26
    static let topCenterSize = CGSize(width: 340, height: 44)
    static let topCenterCompactWidth: CGFloat = 220
    static let topCenterTopMargin: CGFloat = 8
    static let topCenterShadowInset: CGFloat = 16

    static func resolve(
        position: OverlayPosition,
        screenFrame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryLeftWidth: CGFloat?,
        auxiliaryRightWidth: CGFloat?
    ) -> OverlayPlacement {
        if position == .notch,
           safeAreaTop > .zero,
           let left = auxiliaryLeftWidth,
           let right = auxiliaryRightWidth,
           screenFrame.width - left - right > .zero {
            return notchPlacement(screenFrame: screenFrame, notchHeight: safeAreaTop, leftWidth: left, rightWidth: right)
        }
        return topCenterPlacement(screenFrame: screenFrame, visibleFrame: visibleFrame)
    }

    static func shapeSize(in placement: OverlayPlacement, showsMessage: Bool) -> CGSize {
        if let notch = placement.notchSize {
            let extra = showsMessage ? notchMessageRowHeight : .zero
            return CGSize(width: placement.panelFrame.width, height: notch.height + extra)
        }
        let maxWidth = placement.panelFrame.width - 2 * topCenterShadowInset
        let width = showsMessage ? maxWidth : min(topCenterCompactWidth, maxWidth)
        return CGSize(width: width, height: topCenterSize.height)
    }

    private static func notchPlacement(screenFrame: CGRect, notchHeight: CGFloat, leftWidth: CGFloat, rightWidth: CGFloat) -> OverlayPlacement {
        let notch = CGSize(width: screenFrame.width - leftWidth - rightWidth, height: notchHeight)
        let width = min(notch.width + 2 * wingWidth, screenFrame.width)
        let height = notch.height + notchMessageRowHeight
        let notchCenterX = screenFrame.minX + leftWidth + notch.width / 2
        let frame = CGRect(
            x: clampedOriginX(notchCenterX - width / 2, width: width, in: screenFrame),
            y: screenFrame.maxY - height,
            width: width,
            height: height
        )
        return OverlayPlacement(position: .notch, panelFrame: frame, notchSize: notch, shapeTopInset: .zero)
    }

    private static func topCenterPlacement(screenFrame: CGRect, visibleFrame: CGRect) -> OverlayPlacement {
        let width = min(topCenterSize.width + 2 * topCenterShadowInset, screenFrame.width)
        let height = topCenterSize.height + 2 * topCenterShadowInset
        let top = min(visibleFrame.maxY - topCenterTopMargin + topCenterShadowInset, screenFrame.maxY)
        let frame = CGRect(
            x: clampedOriginX(screenFrame.midX - width / 2, width: width, in: screenFrame),
            y: max(top - height, screenFrame.minY),
            width: width,
            height: height
        )
        return OverlayPlacement(position: .topCenter, panelFrame: frame, notchSize: nil, shapeTopInset: topCenterShadowInset)
    }

    private static func clampedOriginX(_ x: CGFloat, width: CGFloat, in screenFrame: CGRect) -> CGFloat {
        min(max(x, screenFrame.minX), screenFrame.maxX - width)
    }
}
