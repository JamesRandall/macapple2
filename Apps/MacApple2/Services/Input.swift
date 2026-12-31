import AppKit
import Carbon.HIToolbox
import A2Kit
import GameController

extension PadButton {
    func isPressed(_ g: GCExtendedGamepad) -> Bool {
        switch self {
        case .a: g.buttonA.isPressed
        case .b: g.buttonB.isPressed
        case .x: g.buttonX.isPressed
        case .y: g.buttonY.isPressed
        case .leftShoulder: g.leftShoulder.isPressed
        case .rightShoulder: g.rightShoulder.isPressed
        case .leftTrigger: g.leftTrigger.isPressed
        case .rightTrigger: g.rightTrigger.isPressed
        case .menu: g.buttonMenu.isPressed
        case .options: g.buttonOptions?.isPressed == true
        }
    }
}

extension MacKey {
    static func name(_ code: UInt16) -> String {
        let named: [Int: String] = [
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_Return: "Return", kVK_Space: "Space", kVK_Tab: "Tab",
            kVK_Delete: "Delete", kVK_Escape: "Esc", kVK_Shift: "Shift", kVK_RightShift: "Right Shift", kVK_Control: "Control", kVK_Option: "Option",
            kVK_RightOption: "Right Option", kVK_ANSI_KeypadEnter: "Enter", kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
        ]
        if let n = named[Int(code)] { return n }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let p = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(code)" }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        var dead: UInt32 = 0, n = 0, chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes {
            _ = UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &chars)
        }
        let s = String(utf16CodeUnits: chars, count: n).uppercased()
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Key \(code)" : s
    }
}

/// The keyboard and the computer's game controllers, as the Apple II's keyboard and
/// its joystick, paddles and mouse.
@MainActor
final class InputCenter {
    static let shared = InputCenter()
    private struct Held { var code: UInt8; /// What SHIFT has to be, if it's not up to the user.
        var shift: Bool? }
    private var held: [UInt16: Held] = [:]
    private var order: [UInt16] = []
    private var modifiers: NSEvent.ModifierFlags = []
    /// Where the mouse has got to, or the paddles are turned to, and its buttons.
    private var mouse = (x: 0.0, y: 0.0), paddles = (x: Keys.middle, y: Keys.middle), buttons: Set<Int> = []
    private weak var host: EmulatorHost?
    private(set) var controllers: [GCController] = []
    /// What's down, for the tests.
    private(set) var pressed = Keys()

    private let shift = Keys.code("shift")!, control = Keys.code("control")!, capsLock = Keys.code("caps lock")!, openApple = Keys.code("open apple")!, closedApple = Keys.code("closed apple")!
    private let fire = [Keys.code("button 0")!, Keys.code("button 1")!], button2 = Keys.code("button 2")!, mouseButton = Keys.code("mouse button")!

    private init() {
        for n in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { InputCenter.shared.refresh() } }
        }
        refresh()
    }

    func attach(_ h: EmulatorHost?) { host = h; update() }

    private func refresh() {
        controllers = GCController.controllers().filter { $0.extendedGamepad != nil }
        for c in controllers {
            c.extendedGamepad?.valueChangedHandler = { _, _ in MainActor.assumeIsolated { InputCenter.shared.update() } }
        }
        update()
    }

    /// What a key would press.
    private func translate(_ code: UInt16, _ characters: String?, _ plain: String?, _ m: NSEvent.ModifierFlags) -> Held? {
        let s = AppSettings.shared
        if s.keyboardJoystick, let j = JoystickKey.allCases.first(where: { s.joystickKeys[$0.rawValue] == code }) { return Keys.code("joy " + j.rawValue).map { Held(code: $0) } }
        if s.keyboardMode == .positions { return MacKey.positions[code].map { Held(code: $0) } }
        if let k = MacKey.same[code] { return Held(code: k) }
        // With CONTROL or an Apple key it's the key that matters, not what it types.
        let old = s.model.isOld
        if !m.isDisjoint(with: [.control, .option]) { return plain?.lowercased().first.flatMap { Keys.stroke($0, old: old) }.map { Held(code: $0.code) } }
        // (With Caps Lock on, the Apple II's is too, and makes its own capitals.)
        let typed = m.contains(.capsLock) && !m.contains(.shift) ? characters?.lowercased() : characters
        guard let c = typed?.first ?? plain?.first, let k = Keys.stroke(c, old: old) else { return MacKey.positions[code].map { Held(code: $0) } }
        return Held(code: k.code, shift: k.shift)
    }

    @discardableResult
    func keyDown(_ code: UInt16, characters: String?, plain: String?, modifiers m: NSEvent.ModifierFlags = []) -> Bool {
        if held[code] != nil { return true }
        guard let h = translate(code, characters, plain, m) else { return false }
        held[code] = h
        order.append(code)
        update()
        return true
    }
    func keyUp(_ code: UInt16) {
        held[code] = nil
        order.removeAll { $0 == code }
        update()
    }
    func flags(_ code: UInt16, _ m: NSEvent.ModifierFlags) { modifiers = m; update() }
    func releaseKeys() { held.removeAll(); order.removeAll(); modifiers = []; buttons = []; update() }

    func update() {
        var k = Keys()
        for h in held.values { k.press(h.code) }
        let s = AppSettings.shared
        // The last key typed has the say about SHIFT.
        let forced = order.reversed().lazy.compactMap { self.held[$0]?.shift }.first
        if forced ?? modifiers.contains(.shift) { k.press(shift) }
        if modifiers.contains(.capsLock) { k.press(capsLock) }
        if modifiers.contains(.control) { k.press(control) }
        // (The bits say which of the two Options it was.)
        if modifiers.contains(.option) {
            if modifiers.rawValue & 0x40 != 0 { k.press(closedApple) }
            if modifiers.rawValue & 0x60 != 0x40 { k.press(openApple) }
        }
        for (i, c) in controllers.prefix(2).enumerated() { if let g = c.extendedGamepad { read(g, player: i, &k) } }
        switch s.mouse {
        case .none: break
        case .mouse:
            if buttons.contains(0) { k.press(mouseButton) }
        case .paddles:
            if paddles.x != Keys.middle || paddles.y != Keys.middle { k.setPaddle(0, paddles.x); k.setPaddle(1, paddles.y) }
            if buttons.contains(0) { k.press(fire[0]) }
            if buttons.contains(1) { k.press(fire[1]) }
        }
        // (Always, so that turning it on and off isn't a jump.)
        k.setMouse(x: Int(mouse.x.rounded(.down)), y: Int(mouse.y.rounded(.down)))
        pressed = k
        host?.setInput(k)
    }

    // MARK: The mouse

    func mouse(_ button: Int, down: Bool) { if down { buttons.insert(button) } else { buttons.remove(button) }; update() }
    func mouseMoved(dx: Double, dy: Double) { mouse = (mouse.x + dx, mouse.y + dy); update() }
    /// The paddles are wherever the pointer is, each 0 to 1.
    func point(x: Double, y: Double) { paddles = (UInt8(255 * min(1, max(0, x))), UInt8(255 * min(1, max(0, y)))); update() }
    /// A stick, from -1 to 1. (It goes round a circle, and the Apple II's went into the corners, so it gets there early.)
    private func paddle(_ v: Double) -> UInt8 { abs(v) < 0.12 ? Keys.middle : UInt8(min(255, max(0, 127.5 + v * 1.35 * 127.5))) }

    // MARK: Controllers

    private func read(_ g: GCExtendedGamepad, player: Int, _ k: inout Keys) {
        let s = AppSettings.shared, x = Double(g.leftThumbstick.xAxis.value), y = -Double(g.leftThumbstick.yAxis.value)
        let pad = [g.dpad.up.isPressed, g.dpad.down.isPressed, g.dpad.left.isPressed, g.dpad.right.isPressed]
        let on = zip(pad, [y < -0.5, y > 0.5, x < -0.5, x > 0.5]).map { $0 || $1 }
        let ways = ["up", "down", "left", "right"]
        if player == 0, s.padDirections == .cursors {
            for (o, w) in zip(on, ways) where o { Keys.code(w).map { k.press($0) } }
        } else if player == 0 {
            // (The D-pad's all the way over; the stick's as far as it's pushed.)
            if x != 0 || y != 0 { k.setPaddle(0, paddle(x)); k.setPaddle(1, paddle(y)) }
            for (o, w) in zip(pad, ways) where o { Keys.code("joy " + w).map { k.press($0) } }
        } else {
            // The second player's has the other two paddles, and the button that's left.
            k.setPaddle(2, pad[2] ? 0 : pad[3] ? 255 : paddle(x))
            k.setPaddle(3, pad[0] ? 0 : pad[1] ? 255 : paddle(y))
        }
        func press(_ n: String) {
            if let c = player == 1 && n.hasPrefix("joy fire") ? button2 : Keys.code(n) { k.press(c) }
        }
        for b in PadButton.allCases where b.isPressed(g) { if let n = s.padButtons[b.rawValue] { press(n) } }
    }
}
