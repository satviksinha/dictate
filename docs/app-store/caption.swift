// Draws a captioned App Store screenshot: two headline lines and a subline over a phone that
// shows one of the plain screenshots.
//
//   swift docs/app-store/caption.swift <screenshot.png> <out.png> "<line 1>" "<line 2>" "<subline>"
//
// Output is 1206 x 2622 with no alpha channel, the size App Store Connect takes.

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count == 6 else {
    FileHandle.standardError.write(Data("usage: caption.swift <in.png> <out.png> <line 1> <line 2> <subline>\n".utf8))
    exit(2)
}
let (inputPath, outputPath) = (arguments[1], arguments[2])
let (lineOne, lineTwo, subline) = (arguments[3], arguments[4], arguments[5])

let canvas = CGSize(width: 1206, height: 2622)

func colour(_ hex: UInt32) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

// The app's own colours (App/Views/Theme.swift, light).
let paper = colour(0xF3F1EC)
let ink = colour(0x131619)
let accentText = colour(0xC2560F)
let secondary = colour(0x6B7076)

/// New York, the serif the app uses for headings.
func serif(_ size: CGFloat, italic: Bool) -> NSFont {
    var descriptor = NSFont.systemFont(ofSize: size, weight: .regular).fontDescriptor
    descriptor = descriptor.withDesign(.serif) ?? descriptor
    if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
    return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
}

guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: inputPath) as CFURL, nil),
    let screenshot = CGImageSourceCreateImageAtIndex(source, 0, nil),
    let context = CGContext(
        data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else {
    FileHandle.standardError.write(Data("couldn't read \(inputPath)\n".utf8))
    exit(1)
}

// Top-left origin, like the screen.
context.translateBy(x: 0, y: canvas.height)
context.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)

context.setFillColor(paper.cgColor)
context.fill(CGRect(origin: .zero, size: canvas))

// Headline: both lines share the largest size at which the longer one fits.
let margin: CGFloat = 96
var size: CGFloat = 132
func headline(_ size: CGFloat) -> [NSAttributedString] {
    [
        NSAttributedString(string: lineOne, attributes: [.font: serif(size, italic: false), .foregroundColor: ink]),
        NSAttributedString(
            string: lineTwo, attributes: [.font: serif(size, italic: true), .foregroundColor: accentText]),
    ]
}
while headline(size).map({ $0.size().width }).max()! > canvas.width - margin * 2 { size -= 2 }

var y: CGFloat = 170
for line in headline(size) {
    let width = line.size().width
    line.draw(at: CGPoint(x: (canvas.width - width) / 2, y: y))
    y += size * 1.14
}

let sub = NSAttributedString(
    string: subline,
    attributes: [.font: NSFont.systemFont(ofSize: 46, weight: .regular), .foregroundColor: secondary, .kern: 0.6])
y += 34
sub.draw(at: CGPoint(x: (canvas.width - sub.size().width) / 2, y: y))
y += sub.size().height

// The phone: a dark body around the screenshot, running off the bottom edge.
let bezel: CGFloat = 20
let screenWidth: CGFloat = 900
let scale = screenWidth / CGFloat(screenshot.width)
let screen = CGRect(
    x: (canvas.width - screenWidth) / 2, y: y + 110, width: screenWidth, height: CGFloat(screenshot.height) * scale)
let screenRadius = 186 * scale
let body = screen.insetBy(dx: -bezel, dy: -bezel)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -30), blur: 90, color: ink.withAlphaComponent(0.22).cgColor)
context.setFillColor(ink.cgColor)
context.addPath(CGPath(roundedRect: body, cornerWidth: screenRadius + bezel, cornerHeight: screenRadius + bezel, transform: nil))
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(CGPath(roundedRect: screen, cornerWidth: screenRadius, cornerHeight: screenRadius, transform: nil))
context.clip()
// Images draw bottom-up; flip back inside the screen.
context.translateBy(x: screen.minX, y: screen.maxY)
context.scaleBy(x: 1, y: -1)
context.interpolationQuality = .high
context.draw(screenshot, in: CGRect(origin: .zero, size: screen.size))
context.restoreGState()

// Simulator screenshots leave out the Dynamic Island.
let island = CGRect(x: screen.minX + 415 * scale, y: screen.minY + 42 * scale, width: 376 * scale, height: 110 * scale)
context.setFillColor(NSColor.black.cgColor)
context.addPath(CGPath(roundedRect: island, cornerWidth: island.height / 2, cornerHeight: island.height / 2, transform: nil))
context.fillPath()

guard let image = context.makeImage(),
    let destination = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: outputPath) as CFURL, UTType.png.identifier as CFString, 1, nil)
else { exit(1) }
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { exit(1) }
print("wrote \(outputPath)")
