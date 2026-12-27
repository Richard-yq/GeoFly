// Draws the GeoFly icon, a winged potato: swift scripts/make_icon.swift <output.iconset>
// or, for the iPhone (square, no margin):  swift scripts/make_icon.swift <output.png>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let square = out.pathExtension == "png"
if !square { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) }

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
}
func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
let ink = rgb(0x5B3A29)

func outlined(_ path: NSBezierPath, _ fill: NSColor, width: CGFloat = 20) {
    fill.setFill(); path.fill()
    ink.setStroke(); path.lineWidth = width; path.lineJoinStyle = .round; path.lineCapStyle = .round; path.stroke()
}

/// Draws `body` again mirrored around the vertical centre line.
func bothSides(_ body: () -> Void) {
    body()
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform(); t.translateX(by: 1024, yBy: 0); t.scaleX(by: -1, yBy: 1); t.concat()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

func paint() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: square ? 0 : 188, yRadius: square ? 0 : 188)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    NSGradient(starting: rgb(0x6CCBFF), ending: rgb(0xD9F4FF))!.draw(in: tile, angle: -90)
    // Clouds
    rgb(0xF6FCFF).setFill()
    for (x, y, s) in [(190.0, 190.0, 1.0), (840.0, 170.0, 1.15), (512.0, 110.0, 1.3)] as [(CGFloat, CGFloat, CGFloat)] {
        oval(x, y, 300 * s, 130 * s).fill(); oval(x - 60 * s, y + 45 * s, 140 * s, 130 * s).fill(); oval(x + 55 * s, y + 55 * s, 160 * s, 150 * s).fill()
    }
    // Sparkles
    rgb(0xFFFFFF, 0.95).setFill()
    for (x, y, r) in [(235.0, 800.0, 40.0), (800.0, 815.0, 30.0), (690.0, 860.0, 16.0)] as [(CGFloat, CGFloat, CGFloat)] {
        let star = NSBezierPath(); star.move(to: p(x, y + r))
        for (dx, dy) in [(1.0, 0.0), (0.0, -1.0), (-1.0, 0.0), (0.0, 1.0)] as [(CGFloat, CGFloat)] {
            star.curve(to: p(x + dx * r, y + dy * r), controlPoint1: p(x, y), controlPoint2: p(x, y))
        }
        star.fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    // Wings, behind the body
    bothSides {
        let wing = NSBezierPath()
        wing.move(to: p(350, 500))
        wing.curve(to: p(160, 700), controlPoint1: p(300, 640), controlPoint2: p(215, 735))
        wing.curve(to: p(158, 590), controlPoint1: p(118, 675), controlPoint2: p(128, 620))
        wing.curve(to: p(182, 490), controlPoint1: p(120, 565), controlPoint2: p(140, 505))
        wing.curve(to: p(245, 405), controlPoint1: p(160, 445), controlPoint2: p(195, 400))
        wing.curve(to: p(350, 430), controlPoint1: p(285, 395), controlPoint2: p(325, 410))
        wing.close()
        outlined(wing, .white)
        let feathers = NSBezierPath()
        feathers.move(to: p(170, 588)); feathers.curve(to: p(235, 580), controlPoint1: p(190, 575), controlPoint2: p(212, 573))
        feathers.move(to: p(194, 488)); feathers.curve(to: p(255, 495), controlPoint1: p(214, 480), controlPoint2: p(236, 484))
        ink.setStroke(); feathers.lineWidth = 15; feathers.lineCapStyle = .round; feathers.stroke()
        // Feet
        outlined(oval(442, 262, 104, 74), rgb(0xE0A45C))
    }

    // Sprout
    let stem = NSBezierPath(); stem.move(to: p(520, 740)); stem.curve(to: p(528, 806), controlPoint1: p(518, 765), controlPoint2: p(520, 785))
    ink.setStroke(); stem.lineWidth = 20; stem.lineCapStyle = .round; stem.stroke()
    for side in [-1.0, 1.0] as [CGFloat] {
        let leaf = NSBezierPath(); leaf.move(to: p(528, 800))
        leaf.curve(to: p(528 + side * 100, 850), controlPoint1: p(528 + side * 15, 860), controlPoint2: p(528 + side * 65, 880))
        leaf.curve(to: p(528, 800), controlPoint1: p(528 + side * 90, 800), controlPoint2: p(528 + side * 45, 785))
        leaf.close(); outlined(leaf, rgb(0x8EDB6B), width: 17)
    }

    // Potato: slightly lopsided, wider at the bottom
    let body = NSBezierPath()
    body.move(to: p(505, 752))
    body.curve(to: p(715, 520), controlPoint1: p(630, 758), controlPoint2: p(690, 650))
    body.curve(to: p(520, 262), controlPoint1: p(748, 360), controlPoint2: p(668, 262))
    body.curve(to: p(300, 500), controlPoint1: p(362, 262), controlPoint2: p(272, 350))
    body.curve(to: p(505, 752), controlPoint1: p(325, 640), controlPoint2: p(385, 748))
    body.close()
    outlined(body, rgb(0xF3C27A), width: 22)
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    let shade = NSBezierPath(rect: NSRect(x: 200, y: 200, width: 640, height: 640))
    shade.append(oval(490, 545, 480, 560)); shade.windingRule = .evenOdd
    rgb(0xDD9C50, 0.45).setFill(); shade.fill()
    rgb(0xFFE3B0, 0.9).setFill()
    let shine = oval(0, 0, 100, 48); let tilt = NSAffineTransform(); tilt.translateX(by: 425, yBy: 668); tilt.rotate(byDegrees: 38); shine.transform(using: tilt as AffineTransform); shine.fill()
    rgb(0xC98842).setFill()  // potato eyes
    oval(600, 660, 26, 18).fill(); oval(632, 628, 16, 12).fill(); oval(385, 345, 26, 18).fill(); oval(640, 370, 20, 14).fill()
    body.lineWidth = 22; ink.setStroke(); body.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // Face
    bothSides {
        ink.setFill(); oval(420, 520, 62, 78).fill()
        rgb(0xFF8F8F, 0.75).setFill(); oval(362, 448, 74, 46).fill()
    }
    NSColor.white.setFill()
    for x in [410, 594] as [CGFloat] { oval(x, 538, 24, 28).fill(); oval(x + 20, 503, 11, 11).fill() }
    let mouth = NSBezierPath(); mouth.move(to: p(472, 468))
    mouth.curve(to: p(552, 468), controlPoint1: p(474, 385), controlPoint2: p(550, 385)); mouth.close()
    NSGraphicsContext.saveGraphicsState()
    outlined(mouth, rgb(0xC2453F), width: 15)
    mouth.addClip(); rgb(0xFF9C9C).setFill(); oval(512, 408, 52, 36).fill()
    NSGraphicsContext.restoreGraphicsState()
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = NSAffineTransform(); scale.scale(by: CGFloat(px) / 1024); scale.concat()
    if square {
        // iOS rounds the corners itself: fill them and enlarge the tile to the edges.
        NSGradient(starting: rgb(0x6CCBFF), ending: rgb(0xD9F4FF))!.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024), angle: -90)
        let grow = NSAffineTransform(); grow.scale(by: 1024 / 824); grow.translateX(by: -100, yBy: -100); grow.concat()
    }
    paint()
    return rep.representation(using: .png, properties: [:])!
}

if square { try draw(1024).write(to: out) }
for size in square ? [] : [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
