import CoreGraphics
import Foundation
import ImageIO

// Geometry follows the macOS icon grid, expressed as fractions of the canvas or of the square.
let pixelSizes = [16, 32, 64, 128, 256, 512, 1_024]
let fileNamePrefix = "icon_"
let fileNameExtension = "png"
let pngTypeIdentifier = "public.png" as CFString
let outputDirectoryComponents = ["SimpleSTT", "Resources", "Assets.xcassets", "AppIcon.appiconset"]

let squareFraction: CGFloat = 824.0 / 1_024.0
let cornerRadiusFraction: CGFloat = 185.0 / 824.0

// Bar metrics are fractions of the square's side. The group spans about half of its width.
let barWidthFraction: CGFloat = 0.07
let barGapFraction: CGFloat = 0.0375
let maxBarHeightFraction: CGFloat = 0.5
let barHeightRatios: [CGFloat] = [0.34, 0.62, 1.0, 0.78, 0.44]
let minimumBarWidth: CGFloat = 1
let minimumBarGap: CGFloat = 1

let backgroundColor = CGColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1)
let barColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

let half: CGFloat = 0.5
let bitsPerComponent = 8
let bytesPerPixelRow = 4
let failureExitCode: Int32 = 1

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(failureExitCode)
}

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func renderIcon(pixels: Int) -> CGImage {
    let canvas = CGFloat(pixels)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: bitsPerComponent,
        bytesPerRow: pixels * bytesPerPixelRow,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fail("Could not create a \(pixels) pixel context") }

    context.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))

    let side = canvas * squareFraction
    let squareOrigin = (canvas - side) * half
    let square = CGRect(x: squareOrigin, y: squareOrigin, width: side, height: side)
    context.setFillColor(backgroundColor)
    context.addPath(roundedRectPath(square, radius: side * cornerRadiusFraction))
    context.fillPath()

    // Whole-pixel widths, gaps and positions keep the bars crisp and separate at small sizes.
    let barWidth = max(minimumBarWidth, (side * barWidthFraction).rounded())
    let barGap = max(minimumBarGap, (side * barGapFraction).rounded())
    let count = CGFloat(barHeightRatios.count)
    let groupWidth = count * barWidth + (count - 1) * barGap
    let groupOrigin = (canvas * half - groupWidth * half).rounded()
    let centerY = canvas * half
    let maxHeight = side * maxBarHeightFraction

    context.setFillColor(barColor)
    for (index, ratio) in barHeightRatios.enumerated() {
        // Even pixel heights keep the vertical center on a pixel boundary.
        let height = max(barWidth, (maxHeight * ratio * half).rounded() / half)
        let bar = CGRect(
            x: groupOrigin + CGFloat(index) * (barWidth + barGap),
            y: centerY - height * half,
            width: barWidth,
            height: height
        )
        context.addPath(roundedRectPath(bar, radius: barWidth * half))
        context.fillPath()
    }

    guard let image = context.makeImage() else { fail("Could not render a \(pixels) pixel image") }
    return image
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, pngTypeIdentifier, 1, nil) else {
        fail("Could not create \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("Could not write \(url.path)") }
}

let repositoryRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let outputDirectory = outputDirectoryComponents.reduce(repositoryRoot) { $0.appendingPathComponent($1, isDirectory: true) }

for pixels in pixelSizes {
    let url = outputDirectory.appendingPathComponent("\(fileNamePrefix)\(pixels)").appendingPathExtension(fileNameExtension)
    writePNG(renderIcon(pixels: pixels), to: url)
    print("Wrote \(url.lastPathComponent) (\(pixels)x\(pixels))")
}
