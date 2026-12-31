import A2Kit
import Foundation

/// What agent tools and the debug adapter drive: an Apple II of their own, or the app's.
public protocol AgentMachine: AnyObject {
    /// Uses the Apple II between slices of emulation.
    func use<T>(_ body: @escaping (A2) throws -> T) throws -> T
    /// Runs on for up to so many emulated seconds, holding these keys.
    /// Returns why the debugger stopped it, if it did.
    func advance(seconds: Double, input: Keys?) throws -> [String: Any]?
    /// The Apple II's its own to run, between calls. (An app can be paused.)
    func setRunning(_ running: Bool) throws
    var isRunning: Bool { get }
    /// Runs at its own speed for as long as `going` says (it’s asked many
    /// times a second), or until it’s stopped. Returns why the debugger did.
    func runOn(while going: () -> Bool) throws -> [String: Any]?
    /// Ends an `advance` early.
    func interrupt()
    /// Puts in a disc or program, as the user would, with the core's options for `open`.
    func open(_ path: String, _ options: [String: Any]) throws -> Any
    /// The disc in a drive, from nought, is about to be taken out, or have another in its place.
    func discGoing(_ drive: Int) throws
}
extension AgentMachine { public func discGoing(_ drive: Int) throws {} }

/// An Apple II without a window, which only runs when asked.
public final class HeadlessMachine: AgentMachine, @unchecked Sendable {
    private let a2: A2
    private let lock = NSRecursiveLock()

    public init() {
        a2 = A2()
        // (What its clock says: the time here.)
        _ = try? a2.command("set_clock", ["seconds": Date().timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT())])
    }

    public func use<T>(_ body: @escaping (A2) throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        return try body(a2)
    }

    /// (From another thread, to stop a long run.)
    private var interrupted = false
    public func interrupt() { interrupted = true }

    public func advance(seconds: Double, input: Keys?) throws -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        interrupted = false
        if let input { a2.input(input) }
        defer { if input != nil { a2.input(Keys()) } }
        let end = a2.now + UInt64(max(0, seconds) * a2.hz)
        var sound = [Int16](repeating: 0, count: 8192)
        while a2.now < end, !interrupted {
            let stop = a2.run(cycles: min(end - a2.now, a2.frameCycles))
            _ = a2.takeAudio(&sound)
            if stop == .debugger { return a2.object("stop_reason") }
        }
        return nil
    }

    public func runOn(while going: () -> Bool) throws -> [String: Any]? {
        var next = Date()
        while going() {
            if let why = try advance(seconds: 1 / 60.0, input: nil) { return why }
            next += 1 / 60.0
            let wait = next.timeIntervalSinceNow
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else if wait < -0.5 { next = Date() }
        }
        return nil
    }

    public func setRunning(_ running: Bool) throws {
        if running { throw A2Error("This Apple II has no window, so it only runs while a tool runs it: use “run”.") }
    }
    public var isRunning: Bool { false }

    public func open(_ path: String, _ options: [String: Any]) throws -> Any {
        try use { try $0.command("open", options.merging(["path": path]) { _, p in p }) }
    }
}

public enum AgentPaths {
    #if os(Linux)
    /// The XDG data folder's.
    public static var supportDirectory: String {
        let data = ProcessInfo.processInfo.environment["XDG_DATA_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSHomeDirectory() + "/.local/share"
        return data + "/MacApple2"
    }
    #else
    public static var supportDirectory: String {
        NSHomeDirectory() + "/Library/Application Support/MacApple2"
    }
    #endif
}
