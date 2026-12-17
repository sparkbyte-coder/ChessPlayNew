// Draws the ChessPlay app icon (1024×1024 PNG): a Cburnett bishop (SVG) on a 2×2 board corner.
// Usage: swift scripts/make_icon.swift Resources/Pieces/cburnett/bB.svg out.png
import AppKit

let args = CommandLine.arguments
let pieceURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

guard let svg = NSImage(contentsOf: pieceURL) else { fatalError("can't read \(pieceURL.path)") }

let size = 1024
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// macOS icon grid: 824 pt rounded square centred on a 1024 canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
ctx.addPath(shape); ctx.setFillColor(color(0xF0D9B5)); ctx.fillPath()
ctx.restoreGState()

// 2×2 board corner in ChessPlay's colours (light #F0D9B5, dark #B58863).
ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let half = body.width / 2
let light = color(0xF0D9B5), dark = color(0xB58863)
for (i, rect) in [CGRect(x: body.minX, y: body.midY, width: half, height: half),
                  CGRect(x: body.midX, y: body.midY, width: half, height: half),
                  CGRect(x: body.minX, y: body.minY, width: half, height: half),
                  CGRect(x: body.midX, y: body.minY, width: half, height: half)].enumerated() {
    ctx.setFillColor(i == 0 || i == 3 ? light : dark)
    ctx.fill(rect)
}
// Gentle top-to-bottom light falloff for depth.
let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                       colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0), color(0x000000, 0.18)] as CFArray,
                       locations: [0, 0.5, 1])!
ctx.drawLinearGradient(shade, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
ctx.restoreGState()

// The bishop, large and centred, with a soft shadow.
let pieceSide: CGFloat = 700
let pieceRect = CGRect(x: (CGFloat(size) - pieceSide) / 2, y: (CGFloat(size) - pieceSide) / 2 + 6,
                       width: pieceSide, height: pieceSide)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 10, height: -20), blur: 30, color: color(0x000000, 0.45))
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
svg.draw(in: pieceRect)
NSGraphicsContext.restoreGraphicsState()
ctx.restoreGState()

// Thin inner edge so the tile reads on light and dark Docks.
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(color(0x000000, 0.12)); ctx.setLineWidth(3); ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: outURL)
print("wrote \(outURL.path)")
