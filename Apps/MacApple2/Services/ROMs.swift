import A2Kit
import Foundation

/// The user's own ROMs: files that MacApple2 keeps a copy of, which the core knows by what's in them.
@MainActor
final class ROMs {
    static let shared = ROMs()
    enum Kind: String, CaseIterable, Identifiable {
        case machine, characters, disk
        var id: Self { self }
        var title: String {
            switch self {
            case .machine: "BASIC and Monitor"
            case .characters: "Characters"
            case .disk: "Disk II Card"
            }
        }
        /// The core's name for one that fits a model.
        @MainActor func name(_ m: Model) -> String {
            switch self {
            case .machine: m.rawValue
            case .characters: m.isOld ? "old characters" : "characters"
            case .disk: "disk"
            }
        }
    }
    struct ROM: Identifiable, Equatable {
        /// The core's name for what it is: a model's, old characters, characters, disk, hard disc or mouse.
        let url: URL, kind: String, name: String, known: Bool
        var id: String { url.lastPathComponent }
    }
    struct Report {
        struct Found: Identifiable { let id = UUID(); let name: String, origin: String, known: Bool, had: Bool }
        struct Rejected: Identifiable { let id = UUID(); let name: String, why: String }
        var found: [Found] = [], rejected: [Rejected] = []
        var summary: String {
            let new = found.filter { !$0.had }.count
            return new == 0 ? (found.isEmpty ? "No ROMs there" : "Nothing new there") : new == 1 ? "Added a ROM" : "Added \(new) ROMs"
        }
    }
    /// The choice that's MacApple2's own.
    static let own = "own"

    /// Whether a card's own ROM has been written: they're only noughts until then.
    static func has(_ card: String) -> Bool { written[card] ?? false }
    private static let written = Dictionary(uniqueKeysWithValues: ["disk2", "harddisc", "mouse"].map { n in (n, (AppSettings.resource("roms/\(n).rom").flatMap { try? Data(contentsOf: $0) } ?? Data()).contains { $0 != 0 }) })
    /// What to say about a disc that can't start, if it can't.
    func whyNoStart(hard: Bool) -> String? {
        if hard { return Self.has("harddisc") ? nil : "MacApple2 hasn’t a ROM for its hard disc card yet, so hard discs can’t start. The Discs window can still read what’s on them." }
        return Self.has("disk2") || fitted(.disk) != nil ? nil : "MacApple2 hasn’t a ROM of its own for the disc drives’ card yet, so discs can’t start without yours: add it in the ROMs window. The Discs window can still read what’s on them."
    }

    var folder: URL { AppSettings.folder("ROMs") }
    private(set) var all: [ROM] = []

    init() { look() }
    func look() {
        all = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }.compactMap { u in
            guard let r = try? A2.command("rom", ["path": u.path]) as? [String: Any], r["valid"] as? Bool == true else { return nil }
            return ROM(url: u, kind: r["kind"] as? String ?? "", name: r["name"] as? String ?? "", known: r["known"] as? Bool ?? false)
        }
    }

    /// (To bring JSON from one thread to another.)
    private struct Answer: @unchecked Sendable { let value: [String: Any] }

    func add(_ urls: [URL]) async -> Report {
        let (paths, to) = (urls.map(\.path), folder.path)
        let r = await Task.detached(priority: .userInitiated) { Result { Answer(value: try A2.command("add_roms", ["paths": paths, "folder": to]) as? [String: Any] ?? [:]) } }.value
        look()
        AppSettings.shared.romsNumber += 1
        switch r {
        case .failure(let e): return Report(rejected: [.init(name: "ROMs", why: e.localizedDescription)])
        case .success(let b):
            let list = { (n: String) in b.value[n] as? [[String: Any]] ?? [] }
            return Report(found: list("found").map { .init(name: $0["name"] as? String ?? "", origin: $0["origin"] as? String ?? "", known: $0["known"] as? Bool ?? false, had: $0["had"] as? Bool ?? false) },
                          rejected: list("rejected").map { .init(name: $0["name"] as? String ?? "", why: $0["why"] as? String ?? "") })
        }
    }
    func remove(_ r: ROM) throws {
        try Platform.trash(r.url)
        look()
        AppSettings.shared.romsNumber += 1
    }

    private func best(_ kind: String) -> ROM? { let l = all.filter { $0.kind == kind }; return l.first(where: \.known) ?? l.first }

    private var model: Model { AppSettings.shared.model }
    /// What there is of a sort, for the model that's chosen.
    func choices(_ k: Kind) -> [ROM] { let n = k.name(model); return all.filter { $0.kind == n } }
    /// Whether there's anything for it to run: only the first of them hasn't a ROM of MacApple2's.
    func canBe(_ m: Model) -> Bool { m != .original || all.contains { $0.kind == m.rawValue } }
    func chosen(_ k: Kind) -> String { AppSettings.shared.roms[k.name(model)] ?? "" }
    func choose(_ k: Kind, _ id: String) { AppSettings.shared.roms[k.name(model)] = id }
    /// The user's that'd be in it, by their choice.
    func fitted(_ k: Kind) -> ROM? {
        let choice = chosen(k)
        if choice == Self.own { return nil }
        return choices(k).first { $0.id == choice } ?? best(k.name(model))
    }
    var fitted: [ROM] { Kind.allCases.compactMap(fitted) }
    func summary(_ k: Kind) -> String { fitted(k)?.name ?? (canBe(model) || k != .machine ? "MacApple2’s own" : "None: it needs one of yours") }
}
