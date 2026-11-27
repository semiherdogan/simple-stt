import CoreGraphics

struct OverlayPlacement: Equatable, Sendable {
    let position: OverlayPosition
    let panelFrame: CGRect
    let notchSize: CGSize?
    let shapeTopInset: CGFloat
}

enum OverlayShapeStyle: Equatable, Sendable {
    case active
    case status(contentWidth: CGFloat)
    case failure(contentWidth: CGFloat)
}

enum OverlayLayout {
    static let wingWidth: CGFloat = 120
    static let notchMessageRowHeight: CGFloat = 26
    static let capsuleSize = CGSize(width: 340, height: 44)
    static let capsuleCompactWidth: CGFloat = 220
    static let capsuleShadowInset: CGFloat = 16
    static let topEdgeMargin: CGFloat = 8
    static let bottomEdgeMargin: CGFloat = 16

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
        let edge: CapsuleEdge = position == .bottomCenter ? .bottom : .top
        return capsulePlacement(edge: edge, screenFrame: screenFrame, visibleFrame: visibleFrame)
    }

    static func shapeSize(in placement: OverlayPlacement, style: OverlayShapeStyle) -> CGSize {
        if let notch = placement.notchSize {
            switch style {
            case .active:
                return CGSize(width: placement.panelFrame.width, height: notch.height)
            case .status(let contentWidth), .failure(let contentWidth):
                let width = min(max(notch.width, contentWidth), placement.panelFrame.width)
                return CGSize(width: width, height: notch.height + notchMessageRowHeight)
            }
        }
        let maxWidth = placement.panelFrame.width - 2 * capsuleShadowInset
        let width = switch style {
        case .failure: maxWidth
        case .active, .status: min(capsuleCompactWidth, maxWidth)
        }
        return CGSize(width: width, height: capsuleSize.height)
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

    private enum CapsuleEdge {
        case top
        case bottom
    }

    private static func capsulePlacement(edge: CapsuleEdge, screenFrame: CGRect, visibleFrame: CGRect) -> OverlayPlacement {
        let width = min(capsuleSize.width + 2 * capsuleShadowInset, screenFrame.width)
        let desiredCapsuleMinY = switch edge {
        case .top: visibleFrame.maxY - topEdgeMargin - capsuleSize.height
        case .bottom: visibleFrame.minY + bottomEdgeMargin
        }
        // Keeps the capsule on screen when the screen is too small for the margin.
        let capsuleMinY = max(min(desiredCapsuleMinY, screenFrame.maxY - capsuleSize.height), screenFrame.minY)
        let capsuleMaxY = capsuleMinY + capsuleSize.height
        let panelMinY = max(capsuleMinY - capsuleShadowInset, screenFrame.minY)
        let panelMaxY = min(capsuleMaxY + capsuleShadowInset, screenFrame.maxY)
        let frame = CGRect(
            x: clampedOriginX(screenFrame.midX - width / 2, width: width, in: screenFrame),
            y: panelMinY,
            width: width,
            height: panelMaxY - panelMinY
        )
        let position: OverlayPosition = edge == .top ? .topCenter : .bottomCenter
        return OverlayPlacement(position: position, panelFrame: frame, notchSize: nil, shapeTopInset: panelMaxY - capsuleMaxY)
    }

    private static func clampedOriginX(_ x: CGFloat, width: CGFloat, in screenFrame: CGRect) -> CGFloat {
        min(max(x, screenFrame.minX), screenFrame.maxX - width)
    }
}
