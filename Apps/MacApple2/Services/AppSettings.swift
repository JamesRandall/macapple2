import A2Kit
import Foundation
import Observation

/// What Settings remembers.
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()
    /// Self-tests keep their settings (and files) apart from the user's.
    nonisolated static let selfTestFolder: URL? = ProcessInfo.processInfo.environment["MACAPPLE2_SELFTEST"].map { URL(fileURLWithPath: $0) }
    nonisolated static var isSelfTest: Bool { selfTestFolder != nil }
    nonisolated(unsafe) static let store: UserDefaults = {
        #if os(Linux)
        guard isSelfTest else { return KeptDefaults(suiteName: nil)! }
        #else
        guard isSelfTest else { return .standard }
        #endif
        let d = UserDefaults(suiteName: "com.accidentalfish.macapple2.selftest")!
        d.removePersistentDomain(forName: "com.accidentalfish.macapple2.selftest")
        return d
    }()
    /// Application Support/MacApple2.
    nonisolated static let folder: URL = {
        let base = selfTestFolder?.appendingPathComponent("Support")
            ?? URL.applicationSupportDirectory.appendingPathComponent("MacApple2")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()
    nonisolated static func folder(_ name: String) -> URL {
        let u = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private static func get<T>(_ key: String, _ or: T) -> T { store.object(forKey: key) as? T ?? or }
    private static func set(_ key: String, _ v: Any?) { store.set(v, forKey: key) }

    // Picture and sound
    var displayStyle = DisplayStyle(rawValue: get("displayStyle", "")) ?? .crt { didSet { Self.set("displayStyle", displayStyle.rawValue) } }
    /// What the Apple II's plugged into.
    var monitor = Monitor(rawValue: get("monitor", "")) ?? .colour { didSet { Self.set("monitor", monitor.rawValue) } }
    var volume = get("volume", 0.7) { didSet { Self.set("volume", volume) } }
    var muted = get("muted", false) { didSet { Self.set("muted", muted) } }
    var discSound = get("discSound", true) { didSet { Self.set("discSound", discSound) } }

    // Running
    /// Discs load as fast as the computer can manage.
    var fastLoading = get("fastLoading", true) { didSet { Self.set("fastLoading", fastLoading) } }
    var rewindEnabled = get("rewind", true) { didSet { Self.set("rewind", rewindEnabled) } }
    var pauseInBackground = get("pauseInBackground", false) { didSet { Self.set("pauseInBackground", pauseInBackground) } }
    var servesAgents = get("servesAgents", true) { didSet { Self.set("servesAgents", servesAgents) } }
    var recent: [String] = get("recent", []) { didSet { Self.set("recent", recent) } }

    // The hardware
    var model = Model(rawValue: get("model", "")) ?? .enhanced { didSet { Self.set("model", model.rawValue) } }
    /// A European one, with 50 frames a second.
    var pal = get("pal", false) { didSet { Self.set("pal", pal) } }
    var mockingboard = get("mockingboard", true) { didSet { Self.set("mockingboard", mockingboard) } }
    var mouseCard = get("mouseCard", true) { didSet { Self.set("mouseCard", mouseCard) } }
    var printer = get("printer", true) { didSet { Self.set("printer", printer) } }
    var clock = get("clock", true) { didSet { Self.set("clock", clock) } }
    /// For each sort of ROM: a file in the ROMs folder, `ROMs.own` for MacApple2's, or nothing for the best there is.
    var roms: [String: String] = get("roms", [:]) { didSet { Self.set("roms", roms) } }
    /// Goes up when ROMs are added or removed.
    var romsNumber = 0

    // The keyboard and joystick
    var keyboardMode = KeyboardMode(rawValue: get("keyboardMode", "")) ?? .characters { didSet { Self.set("keyboardMode", keyboardMode.rawValue) } }
    /// The keyboard's joystick keys are the joystick.
    var keyboardJoystick = get("keyboardJoystick", false) { didSet { Self.set("keyboardJoystick", keyboardJoystick) } }
    /// What the computer's own mouse works.
    var mouse = MouseMode(rawValue: get("mouse", "")) ?? .none { didSet { Self.set("mouse", mouse.rawValue) } }
    var joystickKeys: [String: UInt16] = (get("joystickKeys", [String: Int]()) as [String: Int]).mapValues { UInt16($0) }.merging(JoystickKey.standard) { a, _ in a } {
        didSet { Self.set("joystickKeys", joystickKeys.mapValues { Int($0) }) }
    }
    var padDirections = PadDirections(rawValue: get("padDirections", "")) ?? .joystick { didSet { Self.set("padDirections", padDirections.rawValue) } }
    /// What a game controller's buttons press, by the Apple II's names for its keys.
    var padButtons: [String: String] = get("padButtons", PadButton.standard) { didSet { Self.set("padButtons", padButtons) } }

    func remember(_ u: URL) {
        recent = Array(([u.path] + recent.filter { $0 != u.path }).prefix(12))
    }

    // MARK: ROMs

    /// In the app, or the source tree's when run with `swift run`.
    nonisolated static func resource(_ name: String) -> URL? {
        #if os(Linux)
        Files.shared(name, source: "resources/" + name)
        #else
        if let u = Bundle.main.resourceURL?.appendingPathComponent(name), FileManager.default.fileExists(atPath: u.path) { return u }
        let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../resources/\(name)").standardized
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
        #endif
    }
    /// As the core's set_machine takes it.
    var machine: [String: Any] {
        // (Without its ROM, a II can't be switched on.)
        let model = ROMs.shared.canBe(model) ? model : .enhanced
        return ["model": model.rawValue, "standard": pal ? "PAL" : "NTSC", "mockingboard": mockingboard, "mouse": mouseCard, "printer": printer, "clock": clock,
         "roms": ROMs.shared.fitted.map { ["path": $0.url.path, "model": model.rawValue] }]
    }
    var options: [String: Any] {
        ["discSound": discSound, "monitor": monitor.rawValue, "rewind": rewindEnabled]
    }
}

/// Which Apple II it is, by the core's names.
enum Model: String, CaseIterable, Identifiable {
    case original = "ii", plus = "ii+", e = "iie", enhanced
    var id: Self { self }
    var name: String {
        switch self {
        case .original: "Apple II"
        case .plus: "Apple II+"
        case .e: "Apple IIe"
        case .enhanced: "Enhanced Apple IIe"
        }
    }
    var detail: String {
        switch self {
        case .original: "1977’s, with Integer BASIC in its ROM. It needs a ROM of your own."
        case .plus: "1979’s: 64K with its language card, 40 columns, capitals only."
        case .e: "1983’s: 128K with its card, 80 columns, small letters and the two Apple keys."
        case .enhanced: "1985’s: a 65C02, and MouseText. Most things want this one."
        }
    }
    /// A II or II+, with their own keyboard.
    var isOld: Bool { self == .original || self == .plus }
}

/// What shows the picture.
enum Monitor: String, CaseIterable, Identifiable {
    case colour, rgb, white, green, amber
    var id: Self { self }
    var name: String {
        switch self {
        case .colour: "Composite Colour"
        case .rgb: "RGB Colour"
        case .white: "White"
        case .green: "Green"
        case .amber: "Amber"
        }
    }
    /// One colour, on a tube without stripes.
    var isMonochrome: Bool { self != .colour && self != .rgb }
}

enum DisplayStyle: String, CaseIterable, Identifiable {
    case sharp, smooth, crt
    var id: Self { self }
    var name: String {
        switch self {
        case .sharp: "Sharp Pixels"
        case .smooth: "Smooth"
        case .crt: "CRT"
        }
    }
}
