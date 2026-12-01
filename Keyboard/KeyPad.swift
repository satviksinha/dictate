import UIKit

/// The typing keys: letters, numbers and symbols, drawn and touched by hand.
///
/// One view rather than a button per key, so that a touch in the gap between two keys still
/// lands on the nearer one, and several fingers can type at once. Pop-ups (the enlarged letter
/// and the accent row) are a separate view drawn over the keys and the bar above them.
final class KeyPad: UIView {
    enum Key: Equatable {
        case character(String)
        case shift, delete, space, ret
        case face(Face)
        /// Deletes the word before the cursor (a flick left on delete, or delete held long).
        case deleteWord
        /// Moves the cursor by this many characters (dragging on the space bar).
        case moveCursor(Int)
        /// Opens the emoji panel.
        case emoji
    }

    enum Face: Equatable {
        case letters, numbers, symbols
    }

    enum Shift: Equatable {
        case off, once, locked
    }

    /// Called for every key that types or acts. Delete is reported once per repeat.
    var onKey: ((Key) -> Void)?
    /// Called on every touch-down, for haptics.
    var onTouchDown: (() -> Void)?
    /// Where the finger was when a character key typed, in this view's points.
    var onCharacterTap: ((CGPoint) -> Void)?
    /// A finger drawn across the letters: its path and the time of each point.
    var onSwipe: (([CGPoint], [TimeInterval]) -> Void)?

    var face: Face = .letters { didSet { if face != oldValue { rebuild() } } }
    var shift: Shift = .off { didSet { if shift != oldValue { setNeedsDisplay() } } }
    /// The return key's label from the text field ("send", "search"); nil shows the return arrow.
    var returnTitle: String? { didSet { if returnTitle != oldValue { setNeedsDisplay() } } }

    private struct Placed {
        let key: Key
        var frame: CGRect
    }

    /// What one finger is doing.
    private enum Gesture {
        case key(Placed)
        /// A key, and where the finger is on it.
        /// Held on a letter: choosing among its accents.
        case accents(Placed, options: [String], chosen: Int)
        /// Dragging on the space bar: moving the cursor.
        case cursor(lastX: CGFloat)
        /// Drawing a word across the letters.
        case swipe(points: [CGPoint], times: [TimeInterval])
    }

    private var rows: [[Placed]] = []
    private var touches: [ObjectIdentifier: Gesture] = [:]
    private var startPoints: [ObjectIdentifier: CGPoint] = [:]
    /// Where each finger last chose its key.
    private var keyPoints: [ObjectIdentifier: CGPoint] = [:]
    private var holdTimers: [ObjectIdentifier: Timer] = [:]
    private var deleteTimer: Timer?
    private var deletesSoFar = 0
    private var lastShiftTap = Date.distantPast
    private let popup = KeyPopup()
    /// The line a swipe leaves behind the finger.
    private let trail = CAShapeLayer()

    static let rowHeight: CGFloat = 42
    static let rowGap: CGFloat = 11
    static let keyGap: CGFloat = 6
    static let margin: CGFloat = 3
    static var height: CGFloat { 4 * rowHeight + 3 * rowGap + 12 }
    /// Points of horizontal drag per character the cursor moves.
    static let pointsPerCharacter: CGFloat = 9

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = false
        clipsToBounds = false
        popup.isUserInteractionEnabled = false
        addSubview(popup)
        trail.fillColor = nil
        trail.strokeColor = UIColor(red: 1, green: 0.54, blue: 0.24, alpha: 0.85).cgColor
        trail.lineWidth = 7
        trail.lineCap = .round
        trail.lineJoin = .round
        layer.addSublayer(trail)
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
                [.face(.numbers), .emoji, .space, .ret],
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
                if row.count == 4 {
                    // 123 and emoji share the left edge's room, as on Apple's keyboard.
                    let small = (edge - gap) / 2 + unit * 0.15
                    placed.append(line(row, widths: [small, small, width - 2 * small - edge - 3 * gap, edge], from: Self.margin, y: y))
                } else {
                    placed.append(line(row, widths: [edge, width - 2 * edge - 2 * gap, edge], from: Self.margin, y: y))
                }
            }
        }
        rows = placed
        popup.frame = bounds.insetBy(dx: 0, dy: -60)
        popup.bounds.origin = CGPoint(x: 0, y: -60)
        setNeedsDisplay()
    }

    // MARK: Touch

    /// The key nearest to a point: the row by height, then the closest key in it.
    private func key(at point: CGPoint) -> Placed? {
        guard !rows.isEmpty else { return nil }
        let row = rows.min { abs($0[0].frame.midY - point.y) < abs($1[0].frame.midY - point.y) }!
        return row.min { abs($0.frame.midX - point.x) < abs($1.frame.midX - point.x) }
    }

    private var isMovingCursor: Bool {
        touches.values.contains { if case .cursor = $0 { return true } else { return false } }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let placed = key(at: touch.location(in: self)) else { continue }
            let id = ObjectIdentifier(touch)
            // A new finger landing finishes the key the previous finger is still on, as fast
            // typists roll from one key to the next.
            for (other, gesture) in self.touches {
                guard case .key(let held) = gesture, held.key != .delete, held.key != .shift, held.key != .space
                else { continue }
                holdTimers.removeValue(forKey: other)?.invalidate()
                self.touches[other] = nil
                fire(held.key, at: keyPoints.removeValue(forKey: other))
            }
            self.touches[id] = .key(placed)
            startPoints[id] = touch.location(in: self)
            keyPoints[id] = touch.location(in: self)
            UIDevice.current.playInputClick()
            onTouchDown?()
            switch placed.key {
            case .delete:
                deletesSoFar = 0
                onKey?(.delete)
                startRepeatingDelete()
            case .shift:
                tapShift()
            case .space:
                hold(id, after: 0.35) { [weak self] in self?.beginCursor(id) }
            case .character(let text):
                popup.show(letter: shown(text), over: placed.frame)
                if !Accents.options(for: text).isEmpty {
                    hold(id, after: 0.4) { [weak self] in self?.beginAccents(id, placed) }
                }
            default:
                break
            }
        }
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let point = touch.location(in: self)
            guard let gesture = self.touches[id], let start = startPoints[id] else { continue }
            switch gesture {
            case .key(let placed):
                if placed.key == .space, abs(point.x - start.x) > 12 {
                    // Sliding on space moves the cursor straight away, as on Apple's keyboard.
                    beginCursor(id)
                    moveCursor(id, to: point.x)
                } else if placed.key == .delete, start.x - point.x > 30 {
                    stopRepeatingDelete()
                    self.touches[id] = nil
                    onKey?(.deleteWord)
                } else if case .character = placed.key, face == .letters,
                    hypot(point.x - start.x, point.y - start.y) > placed.frame.width * 0.9, self.touches.count == 1
                {
                    // Moving across the letters draws a word.
                    holdTimers.removeValue(forKey: id)?.invalidate()
                    popup.hide()
                    self.touches[id] = .swipe(points: [start, point], times: [touch.timestamp - 0.05, touch.timestamp])
                    drawTrail([start, point])
                } else if case .character = placed.key, let moved = key(at: point), moved.frame != placed.frame,
                    abs(point.y - start.y) < Self.rowHeight
                {
                    // Sliding to the next key before lifting types that one, as Apple's does.
                    holdTimers.removeValue(forKey: id)?.invalidate()
                    self.touches[id] = .key(moved)
                    keyPoints[id] = point
                    if case .character(let text) = moved.key { popup.show(letter: shown(text), over: moved.frame) }
                }
            case .accents(let placed, let options, _):
                let chosen = popup.accentIndex(at: convert(point, to: popup))
                self.touches[id] = .accents(placed, options: options, chosen: chosen)
                popup.choose(chosen)
            case .cursor:
                moveCursor(id, to: point.x)
            case .swipe(var points, var times):
                for sample in event?.coalescedTouches(for: touch) ?? [touch] {
                    points.append(sample.location(in: self))
                    times.append(sample.timestamp)
                }
                self.touches[id] = .swipe(points: points, times: times)
                drawTrail(points)
            }
        }
        setNeedsDisplay()
    }

    private func drawTrail(_ points: [CGPoint]) {
        let path = UIBezierPath()
        // The last stretch only, so the line follows the finger instead of filling the keys.
        let recent = points.suffix(28)
        guard let first = recent.first else { return }
        path.move(to: first)
        recent.dropFirst().forEach { path.addLine(to: $0) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trail.opacity = 1
        trail.path = path.cgPath
        CATransaction.commit()
    }

    private func clearTrail() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.25
        trail.add(fade, forKey: "fade")
        trail.opacity = 0
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            holdTimers.removeValue(forKey: id)?.invalidate()
            startPoints[id] = nil
            defer { keyPoints[id] = nil }
            guard let gesture = self.touches.removeValue(forKey: id) else { continue }
            switch gesture {
            case .key(let placed):
                switch placed.key {
                case .delete: stopRepeatingDelete()
                case .shift: break
                default: fire(placed.key, at: keyPoints[id])
                }
            case .accents(_, let options, let chosen):
                onKey?(.character(options[chosen]))
            case .cursor:
                break
            case .swipe(let points, let times):
                clearTrail()
                onSwipe?(points, times)
            }
        }
        if self.touches.isEmpty { popup.hide() }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            self.touches[id] = nil
            startPoints[id] = nil
            holdTimers.removeValue(forKey: id)?.invalidate()
        }
        stopRepeatingDelete()
        popup.hide()
        clearTrail()
        setNeedsDisplay()
    }

    private func hold(_ id: ObjectIdentifier, after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        holdTimers[id]?.invalidate()
        holdTimers[id] = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
    }

    private func beginAccents(_ id: ObjectIdentifier, _ placed: Placed) {
        guard case .key(let current) = touches[id], current.frame == placed.frame,
            case .character(let text) = placed.key
        else { return }
        let options = Accents.options(for: text).map { shown($0) }
        let all = [shown(text)] + options
        popup.showAccents(all, over: placed.frame, in: bounds)
        touches[id] = .accents(placed, options: all, chosen: 0)
        onTouchDown?()
    }

    private func beginCursor(_ id: ObjectIdentifier) {
        guard case .key(let placed) = touches[id], placed.key == .space else { return }
        holdTimers.removeValue(forKey: id)?.invalidate()
        touches[id] = .cursor(lastX: startPoints[id]?.x ?? 0)
        onTouchDown?()
        setNeedsDisplay()
    }

    private func moveCursor(_ id: ObjectIdentifier, to x: CGFloat) {
        guard case .cursor(let lastX) = touches[id] else { return }
        let steps = Int((x - lastX) / Self.pointsPerCharacter)
        guard steps != 0 else { return }
        touches[id] = .cursor(lastX: lastX + CGFloat(steps) * Self.pointsPerCharacter)
        onKey?(.moveCursor(steps))
    }

    private func shown(_ text: String) -> String {
        face == .letters && shift != .off ? text.uppercased() : text
    }

    private func fire(_ key: Key, at point: CGPoint? = nil) {
        switch key {
        case .face(let next): face = next
        case .character:
            // The tap first, so the keyboard knows where this letter was aimed when it arrives.
            if let point { onCharacterTap?(point) }
            onKey?(key)
        default: onKey?(key)
        }
    }

    /// The letter keys' centres and spacing, for reading taps as words. nil off the letters face.
    var letterGeometry: (centres: [Character: CGPoint], pitch: CGSize, bottomRowY: CGFloat, space: CGRect?)? {
        guard face == .letters, rows.count == 4 else { return nil }
        var centres: [Character: CGPoint] = [:]
        var bottom: CGFloat = 0
        var space: CGRect?
        for placed in rows.flatMap({ $0 }) {
            switch placed.key {
            case .character(let text):
                guard let letter = text.first, letter.isLetter else { continue }
                centres[letter] = CGPoint(x: placed.frame.midX, y: placed.frame.midY)
                bottom = max(bottom, placed.frame.midY)
            case .space:
                space = placed.frame
            default:
                break
            }
        }
        let first = rows[0][0].frame
        return (centres, CGSize(width: first.width + Self.keyGap, height: Self.rowHeight + Self.rowGap), bottom, space)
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

    /// Held delete repeats letter by letter, then, after a dozen, word by word, as Apple's does.
    private func startRepeatingDelete() {
        stopRepeatingDelete()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.deletesSoFar += 1
                        if self.deletesSoFar < 12 {
                            self.onKey?(.delete)
                        } else if self.deletesSoFar % 3 == 0 {
                            self.onKey?(.deleteWord)
                        }
                    }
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
        let down = Set(touches.values.compactMap { gesture -> String? in
            if case .key(let placed) = gesture { return "\(placed.frame)" }
            return nil
        })
        // While the space bar moves the cursor, the keys go blank, as Apple's do.
        let blank = isMovingCursor
        for row in rows {
            for placed in row {
                let isDown = down.contains("\(placed.frame)")
                let lit = placed.key == .shift && shift != .off
                let action = placed.key == .ret && returnTitle != nil
                let fill: UIColor
                if action {
                    fill = isDown ? UIColor.systemBlue.withAlphaComponent(0.7) : .systemBlue
                } else if lit {
                    fill = .white
                } else if isFunction(placed.key) {
                    fill = isDark ? UIColor(white: isDown ? 0.42 : 0.27, alpha: 1) : UIColor(white: isDown ? 0.99 : 0.68, alpha: 1)
                } else {
                    fill = isDark ? UIColor(white: isDown ? 0.27 : 0.42, alpha: 1) : UIColor(white: isDown ? 0.68 : 0.99, alpha: 1)
                }
                let shape = UIBezierPath(roundedRect: placed.frame, cornerRadius: 5)
                UIColor(white: 0, alpha: isDark ? 0.5 : 0.3).setFill()
                UIBezierPath(roundedRect: placed.frame.offsetBy(dx: 0, dy: 1), cornerRadius: 5).fill()
                (blank ? fill.withAlphaComponent(0.5) : fill).setFill()
                shape.fill()
                if !blank { drawLabel(placed.key, in: placed.frame, lit: lit, action: action) }
            }
        }
    }

    private func drawLabel(_ key: Key, in frame: CGRect, lit: Bool, action: Bool) {
        let ink: UIColor = action ? .white : (lit ? .black : (isDark ? .white : .black))
        switch key {
        case .character(let text):
            draw(text: shown(text), size: face == .letters ? 23 : 21, in: frame, ink: ink)
        case .space:
            draw(text: "space", size: 16, in: frame, ink: ink)
        case .ret:
            if let returnTitle {
                draw(text: returnTitle, size: 16, in: frame, ink: ink)
            } else {
                draw(symbol: "return", in: frame, ink: ink)
            }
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
        case .emoji:
            draw(symbol: "face.smiling", in: frame, ink: ink)
        case .deleteWord, .moveCursor:
            break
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
                case .ret: returnTitle ?? "return"
                case .face(.letters): "letters"
                case .face(.numbers): "numbers"
                case .face(.symbols): "symbols"
                case .emoji: "emoji"
                case .deleteWord, .moveCursor: ""
                }
                return element
            }
        }
        set {}
    }
}

/// Accented letters and extra symbols behind a held key, in the order Apple's US keyboard
/// shows them.
enum Accents {
    static func options(for key: String) -> [String] {
        switch key {
        case "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"]
        case "c": ["ç", "ć", "č"]
        case "e": ["è", "é", "ê", "ë", "ē", "ė", "ę"]
        case "i": ["î", "ï", "í", "ī", "į", "ì"]
        case "l": ["ł"]
        case "n": ["ñ", "ń"]
        case "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ"]
        case "s": ["ß", "ś", "š"]
        case "u": ["û", "ü", "ù", "ú", "ū"]
        case "y": ["ÿ"]
        case "z": ["ž", "ź", "ż"]
        case "-": ["–", "—", "•"]
        case "$": ["¢", "£", "€", "¥", "₹"]
        case "&": ["§"]
        case ".": ["…"]
        case "?": ["¿"]
        case "!": ["¡"]
        case "'": ["‘", "’", "`"]
        case "\"": ["“", "”", "„", "«", "»"]
        case "0": ["°"]
        case "/": ["\\"]
        case "%": ["‰"]
        default: []
        }
    }
}

/// The enlarged letter over a pressed key, and the row of accents for a held one.
private final class KeyPopup: UIView {
    private var letter: String?
    private var keyFrame: CGRect = .zero
    private var accents: [String] = []
    private var accentFrames: [CGRect] = []
    private var chosen = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(letter: String, over frame: CGRect) {
        self.letter = letter
        keyFrame = frame
        accents = []
        setNeedsDisplay()
    }

    func showAccents(_ options: [String], over frame: CGRect, in area: CGRect) {
        keyFrame = frame
        letter = nil
        accents = options
        let width = frame.width
        let total = CGFloat(options.count) * width
        // Opens towards the middle of the keyboard, starting over the held key.
        let leftward = frame.midX > area.midX
        var x = leftward ? frame.maxX - total : frame.minX
        x = min(max(x, area.minX + 2), area.maxX - total - 2)
        let y = frame.minY - frame.height - 14
        accentFrames = options.indices.map { CGRect(x: x + CGFloat($0) * width, y: y, width: width, height: frame.height + 6) }
        if leftward { accentFrames.reverse() }
        chosen = 0
        setNeedsDisplay()
    }

    func choose(_ index: Int) {
        guard index != chosen else { return }
        chosen = index
        setNeedsDisplay()
    }

    /// The accent under a point; out of the row, the nearest end.
    func accentIndex(at point: CGPoint) -> Int {
        guard !accentFrames.isEmpty else { return 0 }
        return accentFrames.indices.min { abs(accentFrames[$0].midX - point.x) < abs(accentFrames[$1].midX - point.x) } ?? 0
    }

    func hide() {
        letter = nil
        accents = []
        setNeedsDisplay()
    }

    private var isDark: Bool { traitCollection.userInterfaceStyle == .dark }

    override func draw(_ rect: CGRect) {
        let fill = isDark ? UIColor(white: 0.42, alpha: 1) : .white
        let ink: UIColor = isDark ? .white : .black
        if let letter {
            // A rounded box above the key, a little wider, joined to it.
            let box = CGRect(
                x: keyFrame.midX - keyFrame.width * 0.75, y: keyFrame.minY - keyFrame.height * 1.25,
                width: keyFrame.width * 1.5, height: keyFrame.height * 1.2)
            let path = UIBezierPath(roundedRect: box, cornerRadius: 9)
            path.append(UIBezierPath(roundedRect: keyFrame.insetBy(dx: 0, dy: -2).offsetBy(dx: 0, dy: -4), cornerRadius: 5))
            UIColor(white: 0, alpha: 0.25).setFill()
            UIBezierPath(roundedRect: box.offsetBy(dx: 0, dy: 1.5), cornerRadius: 9).fill()
            fill.setFill()
            path.fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 34), .foregroundColor: ink]
            let size = (letter as NSString).size(withAttributes: attributes)
            (letter as NSString).draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2), withAttributes: attributes)
        }
        guard !accents.isEmpty, let first = accentFrames.first, let last = accentFrames.last else { return }
        let strip = first.union(last).insetBy(dx: -4, dy: -4)
        UIColor(white: 0, alpha: 0.25).setFill()
        UIBezierPath(roundedRect: strip.offsetBy(dx: 0, dy: 1.5), cornerRadius: 10).fill()
        fill.setFill()
        UIBezierPath(roundedRect: strip, cornerRadius: 10).fill()
        for (index, frame) in accentFrames.enumerated() {
            let picked = index == chosen
            if picked {
                UIColor.systemBlue.setFill()
                UIBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 2), cornerRadius: 6).fill()
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24), .foregroundColor: picked ? UIColor.white : ink,
            ]
            let text = accents[index] as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2), withAttributes: attributes)
        }
    }
}
