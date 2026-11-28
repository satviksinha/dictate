import UIKit

/// The typing keys: letters, numbers and symbols, drawn and touched by hand.
///
/// One view rather than a button per key, so that a touch in the gap between two keys still
/// lands on the nearer one, and several fingers can type at once.
final class KeyPad: UIView {
    enum Key: Equatable {
        case character(String)
        case shift, delete, space, ret
        case face(Face)
    }

    enum Face: Equatable {
        case letters, numbers, symbols
    }

    enum Shift: Equatable {
        case off, once, locked
    }

    /// Called for every key that types or acts. Delete is reported once per repeat.
    var onKey: ((Key) -> Void)?

    var face: Face = .letters { didSet { if face != oldValue { rebuild() } } }
    var shift: Shift = .off { didSet { if shift != oldValue { setNeedsDisplay() } } }

    private struct Placed {
        let key: Key
        var frame: CGRect
    }

    private var rows: [[Placed]] = []
    private var pressed: [ObjectIdentifier: Placed] = [:]
    private var deleteTimer: Timer?
    private var lastShiftTap = Date.distantPast

    static let rowHeight: CGFloat = 42
    static let rowGap: CGFloat = 11
    static let keyGap: CGFloat = 6
    static let margin: CGFloat = 3
    static var height: CGFloat { 4 * rowHeight + 3 * rowGap + 12 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Layout

    private func keys(for face: Face) -> [[Key]] {
        func chars(_ text: String) -> [Key] { text.map { .character(String($0)) } }
        switch face {
        case .letters:
            return [
                chars("qwertyuiop"), chars("asdfghjkl"),
                [.shift] + chars("zxcvbnm") + [.delete],
                [.face(.numbers), .space, .ret],
            ]
        case .numbers:
            return [
                chars("1234567890"), chars("-/:;()$&@\""),
                [.face(.symbols)] + chars(".,?!'") + [.delete],
                [.face(.letters), .space, .ret],
            ]
        case .symbols:
            return [
                chars("[]{}#%^*+="), chars("_\\|~<>€£¥•"),
                [.face(.numbers)] + chars(".,?!'") + [.delete],
                [.face(.letters), .space, .ret],
            ]
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rebuild()
    }

    private func rebuild() {
        let width = bounds.width - 2 * Self.margin
        guard width > 0 else { return }
        let gap = Self.keyGap
        let unit = (width - 9 * gap) / 10
        let side = unit * 1.3
        var placed: [[Placed]] = []

        /// Lays keys of the given widths side by side from x, with the standard gap.
        func line(_ keys: [Key], widths: [CGFloat], from start: CGFloat, y: CGFloat) -> [Placed] {
            var x = start
            return zip(keys, widths).map { key, keyWidth in
                defer { x += keyWidth + gap }
                return Placed(key: key, frame: CGRect(x: x, y: y, width: keyWidth, height: Self.rowHeight))
            }
        }
        func centred(_ keys: [Key], width keyWidth: CGFloat, y: CGFloat) -> [Placed] {
            let total = CGFloat(keys.count) * keyWidth + CGFloat(keys.count - 1) * gap
            return line(keys, widths: Array(repeating: keyWidth, count: keys.count), from: Self.margin + (width - total) / 2, y: y)
        }

        for (index, row) in keys(for: face).enumerated() {
            let y = 6 + CGFloat(index) * (Self.rowHeight + Self.rowGap)
            switch index {
            case 0, 1:
                placed.append(centred(row, width: unit, y: y))
            case 2:
                // Shift (or the symbols key) on the left, delete on the right, the rest between.
                let middle = Array(row.dropFirst().dropLast())
                let room = width - 2 * side - 2 * gap
                let keyWidth = face == .letters ? unit : (room - CGFloat(middle.count - 1) * gap) / CGFloat(middle.count)
                let total = CGFloat(middle.count) * keyWidth + CGFloat(middle.count - 1) * gap
                let start = Self.margin + side + gap + (room - total) / 2
                placed.append(
                    line([row[0]], widths: [side], from: Self.margin, y: y)
                        + line(middle, widths: Array(repeating: keyWidth, count: middle.count), from: start, y: y)
                        + line([row[row.count - 1]], widths: [side], from: Self.margin + width - side, y: y))
            default:
                let edge = unit * 2.5
                placed.append(line(row, widths: [edge, width - 2 * edge - 2 * gap, edge], from: Self.margin, y: y))
            }
        }
        rows = placed
        setNeedsDisplay()
    }

    // MARK: Touch

    /// The key nearest to a point: the row by height, then the closest key in it.
    private func key(at point: CGPoint) -> Placed? {
        guard !rows.isEmpty else { return nil }
        let row = rows.min { abs($0[0].frame.midY - point.y) < abs($1[0].frame.midY - point.y) }!
        return row.min { abs($0.frame.midX - point.x) < abs($1.frame.midX - point.x) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let placed = key(at: touch.location(in: self)) else { continue }
            // A new finger landing finishes the key the previous finger is still on, as fast
            // typists roll from one key to the next.
            for (id, other) in pressed where other.key != .delete && other.key != .shift {
                pressed[id] = nil
                fire(other.key)
            }
            pressed[ObjectIdentifier(touch)] = placed
            UIDevice.current.playInputClick()
            switch placed.key {
            case .delete:
                onKey?(.delete)
                startRepeatingDelete()
            case .shift:
                tapShift()
            default:
                break
            }
        }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let placed = pressed.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            switch placed.key {
            case .delete: stopRepeatingDelete()
            case .shift: break
            default: fire(placed.key)
            }
        }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { pressed[ObjectIdentifier(touch)] = nil }
        stopRepeatingDelete()
        setNeedsDisplay()
    }

    private func fire(_ key: Key) {
        switch key {
        case .face(let next): face = next
        default: onKey?(key)
        }
    }

    private func tapShift() {
        let now = Date.now
        if now.timeIntervalSince(lastShiftTap) < 0.35, shift == .once {
            shift = .locked
        } else {
            shift = shift == .off ? .once : .off
        }
        lastShiftTap = now
    }

    private func startRepeatingDelete() {
        stopRepeatingDelete()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                    MainActor.assumeIsolated { self?.onKey?(.delete) }
                }
            }
        }
    }

    func stopRepeatingDelete() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    // MARK: Drawing

    private var isDark: Bool { traitCollection.userInterfaceStyle == .dark }

    private func isFunction(_ key: Key) -> Bool {
        switch key {
        case .character, .space: false
        default: true
        }
    }

    override func draw(_ rect: CGRect) {
        let down = Set(pressed.values.map { "\($0.frame)" })
        for row in rows {
            for placed in row {
                let isDown = down.contains("\(placed.frame)")
                let lit = placed.key == .shift && shift != .off
                let fill: UIColor
                if lit {
                    fill = isDark ? .white : .white
                } else if isFunction(placed.key) {
                    fill = isDark ? UIColor(white: isDown ? 0.42 : 0.27, alpha: 1) : UIColor(white: isDown ? 0.99 : 0.68, alpha: 1)
                } else {
                    fill = isDark ? UIColor(white: isDown ? 0.27 : 0.42, alpha: 1) : UIColor(white: isDown ? 0.68 : 0.99, alpha: 1)
                }
                let shape = UIBezierPath(roundedRect: placed.frame, cornerRadius: 5)
                UIColor(white: 0, alpha: isDark ? 0.5 : 0.3).setFill()
                UIBezierPath(roundedRect: placed.frame.offsetBy(dx: 0, dy: 1), cornerRadius: 5).fill()
                fill.setFill()
                shape.fill()
                drawLabel(placed.key, in: placed.frame, lit: lit)
            }
        }
    }

    private func drawLabel(_ key: Key, in frame: CGRect, lit: Bool) {
        let ink: UIColor = lit ? .black : (isDark ? .white : .black)
        switch key {
        case .character(let text):
            let shown = face == .letters && shift != .off ? text.uppercased() : text
            draw(text: shown, size: face == .letters ? 23 : 21, in: frame, ink: ink)
        case .space:
            draw(text: "space", size: 16, in: frame, ink: ink)
        case .ret:
            draw(symbol: "return", in: frame, ink: ink)
        case .delete:
            draw(symbol: "delete.left", in: frame, ink: ink)
        case .shift:
            draw(symbol: shift == .locked ? "capslock.fill" : (shift == .once ? "shift.fill" : "shift"), in: frame, ink: ink)
        case .face(let next):
            let title = switch next {
            case .letters: "ABC"
            case .numbers: "123"
            case .symbols: "#+="
            }
            draw(text: title, size: 16, in: frame, ink: ink)
        }
    }

    private func draw(text: String, size: CGFloat, in frame: CGRect, ink: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size), .foregroundColor: ink,
        ]
        let measured = (text as NSString).size(withAttributes: attributes)
        let origin = CGPoint(x: frame.midX - measured.width / 2, y: frame.midY - measured.height / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    private func draw(symbol: String, in frame: CGRect, ink: UIColor) {
        let configuration = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        guard let image = UIImage(systemName: symbol, withConfiguration: configuration)?
            .withTintColor(ink, renderingMode: .alwaysOriginal)
        else { return }
        image.draw(at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
    }

    // MARK: Accessibility

    override var accessibilityElements: [Any]? {
        get {
            rows.flatMap { $0 }.map { placed in
                let element = UIAccessibilityElement(accessibilityContainer: self)
                element.accessibilityFrameInContainerSpace = placed.frame
                element.accessibilityTraits = .keyboardKey
                element.accessibilityLabel = switch placed.key {
                case .character(let text): text
                case .shift: "shift"
                case .delete: "delete"
                case .space: "space"
                case .ret: "return"
                case .face(.letters): "letters"
                case .face(.numbers): "numbers"
                case .face(.symbols): "symbols"
                }
                return element
            }
        }
        set {}
    }
}
