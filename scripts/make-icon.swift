import AppKit
import Foundation

// Renders the OpenThock app icon at 1024×1024. Pure AppKit drawing so the
// icon can be regenerated on any macOS machine without design assets.

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Support/AppIcon.png"

let side = 1024
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: side,
    pixelsHigh: side,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
), let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Could not create the icon bitmap")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.imageInterpolation = .high
graphics.shouldAntialias = true

let canvas = NSRect(x: 0, y: 0, width: side, height: side)

// Transparent canvas.
NSColor.clear.setFill()
canvas.fill()

// Rounded-square body with a soft drop shadow.
let bodyRect = NSRect(x: 42, y: 42, width: 940, height: 940)
let body = NSBezierPath(roundedRect: bodyRect, xRadius: 214, yRadius: 214)

NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
shadow.shadowBlurRadius = 46
shadow.shadowOffset = NSSize(width: 0, height: -18)
shadow.set()
NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1).setFill()
body.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
body.addClip()
let background = NSGradient(colors: [
    NSColor(calibratedRed: 0.18, green: 0.19, blue: 0.23, alpha: 1),
    NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1)
])!
background.draw(in: bodyRect, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Faint inner highlight around the body.
NSGraphicsContext.saveGraphicsState()
let inner = NSBezierPath(
    roundedRect: bodyRect.insetBy(dx: 10, dy: 10),
    xRadius: 204,
    yRadius: 204
)
inner.lineWidth = 3
NSColor.white.withAlphaComponent(0.07).setStroke()
inner.stroke()
NSGraphicsContext.restoreGraphicsState()

// Sound waves on both sides of the keycap.
func drawWaves() {
    let accent = NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.42, alpha: 1)
    let center = NSPoint(x: 512, y: 470)

    for (index, radius) in [292.0, 356.0, 420.0].enumerated() {
        let alpha = 0.85 - Double(index) * 0.16
        accent.withAlphaComponent(alpha).setStroke()

        let left = NSBezierPath()
        left.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: 138,
            endAngle: 222,
            clockwise: false
        )
        left.lineWidth = 19
        left.lineCapStyle = .round
        left.stroke()

        let right = NSBezierPath()
        right.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: -42,
            endAngle: 42,
            clockwise: false
        )
        right.lineWidth = 19
        right.lineCapStyle = .round
        right.stroke()
    }
}

drawWaves()

// Keycap base (the visible skirt).
let baseRect = NSRect(x: 286, y: 232, width: 452, height: 430)
let base = NSBezierPath(roundedRect: baseRect, xRadius: 96, yRadius: 96)
NSGraphicsContext.saveGraphicsState()
let keyShadow = NSShadow()
keyShadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
keyShadow.shadowBlurRadius = 28
keyShadow.shadowOffset = NSSize(width: 0, height: -14)
keyShadow.set()
NSColor(calibratedRed: 0.72, green: 0.67, blue: 0.58, alpha: 1).setFill()
base.fill()
NSGraphicsContext.restoreGraphicsState()

// Keycap top face.
let topRect = NSRect(x: 300, y: 282, width: 424, height: 392)
let top = NSBezierPath(roundedRect: topRect, xRadius: 78, yRadius: 78)
NSGraphicsContext.saveGraphicsState()
top.addClip()
let keyGradient = NSGradient(colors: [
    NSColor(calibratedRed: 1.0, green: 0.99, blue: 0.96, alpha: 1),
    NSColor(calibratedRed: 0.91, green: 0.88, blue: 0.81, alpha: 1)
])!
keyGradient.draw(in: topRect, angle: -72)
NSGraphicsContext.restoreGraphicsState()

// Dished center of the keycap.
let dishRect = NSRect(x: 352, y: 356, width: 320, height: 252)
let dish = NSBezierPath(roundedRect: dishRect, xRadius: 58, yRadius: 58)
NSGraphicsContext.saveGraphicsState()
dish.addClip()
let dishGradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.94, green: 0.91, blue: 0.85, alpha: 1),
    NSColor(calibratedRed: 1.0, green: 0.995, blue: 0.98, alpha: 1)
])!
dishGradient.draw(in: dishRect, angle: 90)
NSGraphicsContext.restoreGraphicsState()

let dishEdge = NSBezierPath(roundedRect: dishRect, xRadius: 58, yRadius: 58)
dishEdge.lineWidth = 4
NSColor.black.withAlphaComponent(0.06).setStroke()
dishEdge.stroke()

// Tiny accent notch at the bottom of the cap to suggest a switch stem.
let notch = NSBezierPath(
    roundedRect: NSRect(x: 482, y: 250, width: 60, height: 16),
    xRadius: 8,
    yRadius: 8
)
NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.42, alpha: 0.9).setFill()
notch.fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode the icon as PNG")
}

let url = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: url)
print("Wrote \(outputPath) (\(bitmap.pixelsWide)×\(bitmap.pixelsHigh))")
