import AppKit

// Renders the installer window background. Layout math is in points, matching the
// Finder window used by scripts/create-dmg.sh (660x400, app icon at (170, 190),
// Applications link at (490, 190), measured from the top-left).
// Usage: swift scripts/make-dmg-background.swift <output.png> <scale>
let widthPt: CGFloat = 660
let heightPt: CGFloat = 400
let output = CommandLine.arguments[1]
let scale = CGFloat(Double(CommandLine.arguments.dropFirst(2).first ?? "1") ?? 1)

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(widthPt * scale), pixelsHigh: Int(heightPt * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { fatalError("could not create bitmap") }
// Point size = window size, so drawing below uses points and the pixel density follows `scale`.
bitmap.size = NSSize(width: widthPt, height: heightPt)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
guard let ctx = NSGraphicsContext.current?.cgContext else { fatalError("no context") }

// Light background keeps Finder's icon labels legible in both light and dark mode.
let colors = [
    NSColor(calibratedRed: 0.92, green: 0.98, blue: 0.96, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.99, green: 1.0, blue: 1.0, alpha: 1).cgColor
]
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: heightPt), end: .zero, options: [])

func centered(_ text: String, size: CGFloat, weight: NSFont.Weight, white: CGFloat, top: CGFloat, height: CGFloat) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let string = NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(calibratedWhite: white, alpha: 1),
        .paragraphStyle: paragraph
    ])
    string.draw(in: NSRect(x: 0, y: heightPt - top - height, width: widthPt, height: height))
}
centered("Instalar PR Pulse", size: 28, weight: .bold, white: 0.13, top: 46, height: 40)
centered("Arraste o app para a pasta Applications", size: 14, weight: .regular, white: 0.42, top: 90, height: 24)

// Arrow between the two icon slots; Finder draws the real icons on top at (170, 190) and (490, 190).
let teal = NSColor(calibratedRed: 0.0, green: 0.62, blue: 0.54, alpha: 1)
let y = heightPt - 190
let start: CGFloat = 240, end: CGFloat = 420, shaftEnd = end - 10
ctx.setStrokeColor(teal.cgColor)
ctx.setFillColor(teal.cgColor)
ctx.setLineWidth(3.5)
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: start, y: y))
ctx.addLine(to: CGPoint(x: shaftEnd, y: y))
ctx.strokePath()
ctx.move(to: CGPoint(x: end, y: y))
ctx.addLine(to: CGPoint(x: shaftEnd - 1, y: y + 7))
ctx.addLine(to: CGPoint(x: shaftEnd - 1, y: y - 7))
ctx.closePath()
ctx.fillPath()

NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("could not encode png") }
try png.write(to: URL(fileURLWithPath: output))
print("wrote \(output) (\(bitmap.pixelsWide)x\(bitmap.pixelsHigh))")
