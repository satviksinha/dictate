// Draws the five frames of the setup guide that floats over iOS Settings (Picture in Picture).
// Usage: swift make.swift <out-dir>   then see make.sh, which joins them into the video.

import AppKit

let steps = ["Tap Keyboards", "Turn on Dictate", "Turn on Allow Full Access", "Tap Allow", "Come back to Dictate"]
let size = NSSize(width: 720, height: 480)
let slate = NSColor(srgbRed: 0.075, green: 0.086, blue: 0.098, alpha: 1)
let ink = NSColor(srgbRed: 0.91, green: 0.92, blue: 0.93, alpha: 1)
let muted = NSColor(srgbRed: 0.60, green: 0.63, blue: 0.66, alpha: 1)
let orange = NSColor(srgbRed: 1.0, green: 0.54, blue: 0.24, alpha: 1)
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func draw(current: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    slate.setFill()
    NSRect(origin: .zero, size: size).fill()

    // Header: the five bars of the icon, then the title. AppKit's origin is bottom-left.
    let heights: [CGFloat] = [200, 440, 620, 340, 160].map { $0 / 620 * 40 }
    var x: CGFloat = 44
    orange.setFill()
    for height in heights {
        NSBezierPath(roundedRect: NSRect(x: x, y: 420 - height / 2, width: 7, height: height), xRadius: 3.5, yRadius: 3.5).fill()
        x += 12
    }
    let title = NSAttributedString(
        string: "Set up Dictate",
        attributes: [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: orange])
    title.draw(at: NSPoint(x: 120, y: 402))

    for (index, step) in steps.enumerated() {
        let y = 318 - CGFloat(index) * 70
        let isCurrent = index == current
        let isDone = index < current
        let badge = NSRect(x: 44, y: y - 2, width: 48, height: 48)
        let circle = NSBezierPath(ovalIn: badge)
        if isCurrent {
            orange.setFill()
            circle.fill()
        } else {
            (isDone ? orange.withAlphaComponent(0.5) : muted.withAlphaComponent(0.5)).setStroke()
            circle.lineWidth = 2.5
            circle.stroke()
        }
        let number = NSAttributedString(
            string: isDone ? "✓" : "\(index + 1)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 26, weight: .bold),
                .foregroundColor: isCurrent ? slate : (isDone ? orange.withAlphaComponent(0.7) : muted),
            ])
        let numberSize = number.size()
        number.draw(at: NSPoint(x: badge.midX - numberSize.width / 2, y: badge.midY - numberSize.height / 2))
        let label = NSAttributedString(
            string: step,
            attributes: [
                .font: NSFont.systemFont(ofSize: 40, weight: isCurrent ? .bold : .medium),
                .foregroundColor: isCurrent ? ink : muted.withAlphaComponent(isDone ? 0.7 : 1),
            ])
        label.draw(at: NSPoint(x: 112, y: y - 3))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for index in steps.indices {
    try draw(current: index).write(to: out.appendingPathComponent("step\(index + 1).png"))
}
