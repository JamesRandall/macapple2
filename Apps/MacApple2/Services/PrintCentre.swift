import A2Kit
import Foundation
import Observation

/// Everything the Apple II has printed, on paper.
@MainActor @Observable
final class PrintCentre {
    static let shared = PrintCentre()
    private(set) var bytes: [UInt8] = []
    private(set) var pages = Printout([])
    var settings = PrintSettings() { didSet { lay() } }
    @ObservationIgnored private var laying = false
    /// The Apple II's own characters, by their Unicode: seven dots across, the first in the byte's top bit.
    @ObservationIgnored let font: [UInt32: [UInt8]] = {
        guard let u = AppSettings.resource("roms/characters.rom"), let d = try? Data(contentsOf: u), d.count >= 0x400 else { return [:] }
        func turned(_ b: UInt8) -> UInt8 { (0..<7).reduce(0) { b >> $1 & 1 != 0 ? $0 | 0x80 >> $1 : $0 } }
        return Dictionary(uniqueKeysWithValues: (32..<127).map { c in (UInt32(c), d[(c * 8)..<(c * 8 + 8)].map(turned)) })
    }()

    func print(_ b: [UInt8]) {
        bytes += b
        bytes.removeFirst(max(0, bytes.count - 4_000_000))
        guard !laying else { return }
        laying = true
        Task { try? await Task.sleep(for: .milliseconds(120)); laying = false; lay() }
    }
    private func lay() { pages = Printout(bytes, settings: settings) }
    func clear() { bytes = []; lay() }

    var pdf: Data { pages.pdf(font: font, title: "Printed by MacApple2") }
    func exportPDF() {
        Platform.save(as: "Printout.pdf") { [self] u in
            do { try pdf.write(to: u) } catch { Machine.shared.error = error.localizedDescription }
        }
    }
}
