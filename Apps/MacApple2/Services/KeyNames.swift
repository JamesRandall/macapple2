#if os(macOS)
import Carbon.HIToolbox
#endif
import A2Kit
import Foundation

// (The keys' own names, kVK_ and so on, are Carbon's. Linux/Services/KeyCodes.swift has the same ones.)

/// How the computer's keys become the Apple II's.
enum KeyboardMode: String, CaseIterable, Identifiable {
    /// What's typed is what the computer's keys say, whichever keys the Apple II needed for it.
    case characters
    /// Each key's the one in the same place on an Apple II.
    case positions
    var id: Self { self }
    var name: String { self == .characters ? "What the \(Platform.computer)’s keys say" : "Where they are on an Apple II" }
}

/// The joystick on the keyboard, by the core's names after "joy".
enum JoystickKey: String, CaseIterable, Identifiable {
    case up, down, left, right, fire, fire2 = "fire 2"
    var id: Self { self }
    var name: String { self == .fire ? "Button 0" : self == .fire2 ? "Button 1" : rawValue.capitalized }
    static let standard: [String: UInt16] = [
        "up": UInt16(kVK_UpArrow), "down": UInt16(kVK_DownArrow), "left": UInt16(kVK_LeftArrow), "right": UInt16(kVK_RightArrow), "fire": UInt16(kVK_Space), "fire 2": UInt16(kVK_Tab),
    ]
}

/// What the computer's mouse is, to the Apple II.
enum MouseMode: String, CaseIterable, Identifiable {
    case none, mouse, paddles
    var id: Self { self }
    var name: String {
        switch self {
        case .none: "Nothing"
        case .mouse: "The Apple II’s mouse"
        case .paddles: "Paddles, or a joystick"
        }
    }
}

/// What a game controller's stick and D-pad do.
enum PadDirections: String, CaseIterable, Identifiable {
    case joystick, cursors
    var id: Self { self }
    var name: String { self == .joystick ? "The joystick" : "The arrow keys" }
}

enum PadButton: String, CaseIterable, Identifiable {
    case a, b, x, y, leftShoulder, rightShoulder, leftTrigger, rightTrigger, menu, options
    var id: Self { self }
    var name: String {
        switch self {
        case .a: "A, or Cross"
        case .b: "B, or Circle"
        case .x: "X, or Square"
        case .y: "Y, or Triangle"
        case .leftShoulder: "Left shoulder"
        case .rightShoulder: "Right shoulder"
        case .leftTrigger: "Left trigger"
        case .rightTrigger: "Right trigger"
        case .menu: "Menu"
        case .options: "Options"
        }
    }
    /// (By the core's names. A second controller's “joy fire” is button 2.)
    static let standard = ["a": "joy fire", "b": "joy fire 2", "x": "space", "y": "return", "leftTrigger": "joy fire", "rightTrigger": "joy fire 2", "leftShoulder": "1", "rightShoulder": "2", "menu": "return", "options": "esc"]
}

enum MacKey {
    /// Keys that are the same in both modes. (Both the Apple keys are Option's as well, but not every keyboard has two of those to spare.)
    private static let always: [Int: String] = [
        kVK_UpArrow: "up", kVK_DownArrow: "down", kVK_LeftArrow: "left", kVK_RightArrow: "right", kVK_Return: "return", kVK_ANSI_KeypadEnter: "return",
        kVK_ForwardDelete: "delete", kVK_Escape: "esc", kVK_Tab: "tab", kVK_Space: "space", kVK_F1: "open apple", kVK_F2: "closed apple", kVK_F3: "button 2", kVK_F12: "reset", kVK_PageUp: "reset",
    ]
    /// Backspace is the left arrow, which is how an Apple II rubs out: DELETE only does in programs that know of it.
    private static let typed: [Int: String] = [kVK_Delete: "left"]
    private static let placed: [Int: String] = [
        kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9", kVK_ANSI_0: "0",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_Delete: "delete", kVK_ANSI_Q: "q", kVK_ANSI_W: "w", kVK_ANSI_E: "e", kVK_ANSI_R: "r", kVK_ANSI_T: "t", kVK_ANSI_Y: "y", kVK_ANSI_U: "u",
        kVK_ANSI_I: "i", kVK_ANSI_O: "o", kVK_ANSI_P: "p", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_A: "a", kVK_ANSI_S: "s", kVK_ANSI_D: "d",
        kVK_ANSI_F: "f", kVK_ANSI_G: "g", kVK_ANSI_H: "h", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_L: "l", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
        kVK_ANSI_Z: "z", kVK_ANSI_X: "x", kVK_ANSI_C: "c", kVK_ANSI_V: "v", kVK_ANSI_B: "b", kVK_ANSI_N: "n", kVK_ANSI_M: "m",
        kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`", kVK_ISO_Section: "`",
    ]
    static let same = coded(always.merging(typed) { a, _ in a }), positions = coded(always.merging(placed) { a, _ in a })
    private static func coded(_ m: [Int: String]) -> [UInt16: UInt8] {
        Dictionary(uniqueKeysWithValues: m.compactMap { k, n in Keys.code(n).map { (UInt16(k), $0) } })
    }
}
