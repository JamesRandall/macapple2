import A2Kit
import CGtk
import CSDL3
import Foundation
import Observation

/// The keyboard and the computer's game controllers (through SDL), as the
/// Apple II's keyboard, joystick, paddles and mouse.
@MainActor @Observable
final class InputCenter {
    static let shared = InputCenter()
    struct Modifiers: OptionSet {
        let rawValue: Int
        static let shift = Modifiers(rawValue: 1), control = Modifiers(rawValue: 2), closedApple = Modifiers(rawValue: 4), openApple = Modifiers(rawValue: 8), capsLock = Modifiers(rawValue: 16)
    }
    private struct Held { var code: UInt8; /// What SHIFT has to be, if it's not up to the user.
        var shift: Bool? }
    @ObservationIgnored private var held: [UInt16: Held] = [:]
    @ObservationIgnored private var order: [UInt16] = []
    @ObservationIgnored private var modifiers: Modifiers = []
    /// Where the mouse has got to, or the paddles are turned to, and its buttons.
    @ObservationIgnored private var mouse = (x: 0.0, y: 0.0)
    @ObservationIgnored private var paddles = (x: Keys.middle, y: Keys.middle)
    @ObservationIgnored private var buttons: Set<Int> = []
    @ObservationIgnored private weak var host: EmulatorHost?
    @ObservationIgnored private var pads: [(id: SDL_JoystickID, pad: OpaquePointer)] = []
    /// What the controllers call themselves.
    private(set) var names: [String] = []
    /// What's down, for the tests.
    @ObservationIgnored private(set) var pressed = Keys()

    @ObservationIgnored private let shift = Keys.code("shift")!
    @ObservationIgnored private let control = Keys.code("control")!
    @ObservationIgnored private let capsLock = Keys.code("caps lock")!
    @ObservationIgnored private let openApple = Keys.code("open apple")!
    @ObservationIgnored private let closedApple = Keys.code("closed apple")!
    @ObservationIgnored private let fire = [Keys.code("button 0")!, Keys.code("button 1")!]
    @ObservationIgnored private let button2 = Keys.code("button 2")!
    @ObservationIgnored private let mouseButton = Keys.code("mouse button")!

    private init() {
        guard SDL.controllers else { return }
        // SDL's events, looked for often enough for a controller.
        g_timeout_add(8, { _ in MainActor.assumeIsolated { InputCenter.shared.look() }; return 1 }, nil)
    }

    private func look() {
        var e = SDL_Event(), changed = false
        while SDL_PollEvent(&e) {
            switch SDL_EventType(rawValue: e.type) {
            case SDL_EVENT_GAMEPAD_ADDED:
                if let p = SDL_OpenGamepad(e.gdevice.which) { pads.append((e.gdevice.which, p)) }
                refresh()
            case SDL_EVENT_GAMEPAD_REMOVED:
                if let i = pads.firstIndex(where: { $0.id == e.gdevice.which }) { SDL_CloseGamepad(pads.remove(at: i).pad) }
                refresh()
            case SDL_EVENT_GAMEPAD_AXIS_MOTION, SDL_EVENT_GAMEPAD_BUTTON_DOWN, SDL_EVENT_GAMEPAD_BUTTON_UP: changed = true
            default: break
            }
        }
        if changed { update() }
    }
    private func refresh() {
        names = pads.map { SDL_GetGamepadName($0.pad).map { String(cString: $0) } ?? "Controller" }
        update()
    }

    func attach(_ h: EmulatorHost?) { host = h; update() }

    // MARK: The keyboard

    /// What a key would press.
    private func translate(_ code: UInt16, _ characters: String?, _ plain: String?, _ m: Modifiers) -> Held? {
        let s = AppSettings.shared
        if s.keyboardJoystick, let j = JoystickKey.allCases.first(where: { s.joystickKeys[$0.rawValue] == code }) { return Keys.code("joy " + j.rawValue).map { Held(code: $0) } }
        if s.keyboardMode == .positions { return MacKey.positions[code].map { Held(code: $0) } }
        if let k = MacKey.same[code] { return Held(code: k) }
        // With CONTROL or an Apple key it's the key that matters, not what it types.
        let old = s.model.isOld
        if !m.isDisjoint(with: [.control, .openApple, .closedApple]) { return plain?.lowercased().first.flatMap { Keys.stroke($0, old: old) }.map { Held(code: $0.code) } }
        // (With Caps Lock on, the Apple II's is too, and makes its own capitals.)
        let typed = m.contains(.capsLock) && !m.contains(.shift) ? characters?.lowercased() : characters
        guard let c = typed?.first ?? plain?.first, let k = Keys.stroke(c, old: old) else { return MacKey.positions[code].map { Held(code: $0) } }
        return Held(code: k.code, shift: k.shift)
    }

    @discardableResult
    func keyDown(_ code: UInt16, characters: String?, plain: String?, modifiers m: Modifiers = []) -> Bool {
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
    /// The app's own shortcuts are left Alt's, and never reach the Apple II.
    private func isShortcut(_ s: GdkModifierType) -> Bool {
        s.rawValue & GDK_SUPER_MASK.rawValue != 0 || s.rawValue & GDK_ALT_MASK.rawValue != 0 && !modifiers.contains(.closedApple) && held[UInt16(kVK_RightOption)] == nil
    }
    /// A key as GTK has it. Says whether it was the Apple II's.
    func press(value: UInt32, hardware: UInt32, state: GdkModifierType) -> Bool {
        guard let code = PCKeys.macCode(hardware) else { return false }
        if state.rawValue & GDK_LOCK_MASK.rawValue != 0 { modifiers.insert(.capsLock) } else { modifiers.remove(.capsLock) }
        switch Int(code) {
        case kVK_Shift, kVK_RightShift: set(.shift, true); return true
        case kVK_Control: set(.control, true); return true
        case kVK_CapsLock: update(); return true
        case kVK_RightControl:
            if !keyDown(code, characters: nil, plain: nil) { set(.openApple, true) }
            return true
        case kVK_RightOption:
            // The joystick's, or Closed Apple; unless it's AltGr, for another symbol on a key.
            if keyDown(code, characters: nil, plain: nil) { return true }
            guard value == UInt32(GDK_KEY_Alt_R) else { return false }
            set(.closedApple, true)
            return true
        case kVK_Option, kVK_Command, kVK_RightCommand: return false
        default: break
        }
        if isShortcut(state) { return false }
        // (Should one have come up where it wasn't heard.)
        if state.rawValue & GDK_SHIFT_MASK.rawValue == 0 { modifiers.remove(.shift) } else { modifiers.insert(.shift) }
        if state.rawValue & GDK_CONTROL_MASK.rawValue == 0 { modifiers.remove(.control) }
        return keyDown(code, characters: Self.character(value), plain: PCKeys.plain(hardware), modifiers: modifiers)
    }
    func release(hardware: UInt32) {
        guard let code = PCKeys.macCode(hardware) else { return }
        switch Int(code) {
        case kVK_Shift, kVK_RightShift: set(.shift, false)
        case kVK_Control: set(.control, false)
        case kVK_RightControl: set(.openApple, false); keyUp(code)
        case kVK_RightOption: set(.closedApple, false); keyUp(code)
        default: keyUp(code)
        }
    }
    static func character(_ value: UInt32) -> String? {
        UnicodeScalar(gdk_keyval_to_unicode(value)).flatMap { $0.value >= 32 ? String(Character($0)) : nil }
    }
    private func set(_ m: Modifiers, _ on: Bool) {
        if on { modifiers.insert(m) } else { modifiers.remove(m) }
        update()
    }
    func releaseKeys() { held.removeAll(); order.removeAll(); modifiers = []; buttons = []; update() }

    // MARK: All of it

    func update() {
        var k = Keys()
        for h in held.values { k.press(h.code) }
        let s = AppSettings.shared
        // The last key typed has the say about SHIFT.
        let forced = order.reversed().lazy.compactMap { self.held[$0]?.shift }.first
        if forced ?? modifiers.contains(.shift) { k.press(shift) }
        if modifiers.contains(.capsLock) { k.press(capsLock) }
        if modifiers.contains(.control) { k.press(control) }
        if modifiers.contains(.openApple) { k.press(openApple) }
        if modifiers.contains(.closedApple) { k.press(closedApple) }
        for (i, c) in pads.prefix(2).enumerated() { read(c.pad, player: i, &k) }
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

    private func axis(_ p: OpaquePointer, _ a: SDL_GamepadAxis) -> Double { Double(SDL_GetGamepadAxis(p, a)) / 32767 }
    private func read(_ p: OpaquePointer, player: Int, _ k: inout Keys) {
        let s = AppSettings.shared, x = axis(p, SDL_GAMEPAD_AXIS_LEFTX), y = axis(p, SDL_GAMEPAD_AXIS_LEFTY)
        let pad = [SDL_GAMEPAD_BUTTON_DPAD_UP, SDL_GAMEPAD_BUTTON_DPAD_DOWN, SDL_GAMEPAD_BUTTON_DPAD_LEFT, SDL_GAMEPAD_BUTTON_DPAD_RIGHT].map { SDL_GetGamepadButton(p, $0) }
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
        for b in PadButton.allCases where b.isPressed(p) { if let n = s.padButtons[b.rawValue] { press(n) } }
    }
}

extension PadButton {
    /// By where they are, and not what they're called.
    func isPressed(_ p: OpaquePointer) -> Bool {
        switch self {
        case .a: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_SOUTH)
        case .b: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_EAST)
        case .x: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_WEST)
        case .y: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_NORTH)
        case .leftShoulder: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER)
        case .rightShoulder: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER)
        case .leftTrigger: SDL_GetGamepadAxis(p, SDL_GAMEPAD_AXIS_LEFT_TRIGGER) > 8000
        case .rightTrigger: SDL_GetGamepadAxis(p, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER) > 8000
        case .menu: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_START)
        case .options: SDL_GetGamepadButton(p, SDL_GAMEPAD_BUTTON_BACK)
        }
    }
}

extension PCKeys {
    /// What a key types by itself.
    @MainActor static func plain(_ hardware: UInt32) -> String? {
        var v: guint = 0
        guard gdk_display_translate_key(gdk_display_get_default(), hardware, GdkModifierType(rawValue: 0), 0, &v, nil, nil, nil) != 0 else { return nil }
        return InputCenter.character(v)
    }
}
