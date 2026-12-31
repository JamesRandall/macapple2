import A2Kit
import SwiftUI

/// The first thing MacApple2 shows (unless Settings says otherwise): its
/// three parts, the Apple II, the Game Library and the debugger, and things
/// worth trying. (After MacApple2’s sisters’.)
struct WelcomeScreen: View {
    static let title = "Welcome to MacApple2"
    @AppStorage(LaunchScreen.key, store: AppSettings.store) private var launch = LaunchScreen.preference
    @State private var library = GameLibrary.shared
    @State private var unseen = WhatsNew.unseen

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            hero
            HStack(alignment: .top, spacing: 18) { consoleCard; gamesCard; debugCard }
                .fixedSize(horizontal: false, vertical: true)
            explore
            footer
        }
        .padding(.horizontal, 36).padding(.top, 30).padding(.bottom, 22)
        .frame(width: 1060)
        .background(HomeBackground())
        .preferredColorScheme(.dark)
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first(where: Machine.canOpen) else { return false }
            go { Machine.shared.open(u) }
            return true
        }
    }

    private func go(_ action: () -> Void) {
        action()
        Windows.dismiss?(id: Windows.ID.welcome.rawValue)
    }

    // MARK: Hero

    private var hero: some View {
        HStack(alignment: .center, spacing: 32) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Welcome to").font(.title2.weight(.medium)).foregroundStyle(.secondary)
                Text("MacApple2")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [.white, Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
                Text("The computer that stayed in the shops for sixteen years, on yours. Load a disc, write some BASIC, or take the whole machine apart while it runs.")
                    .font(.title3).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 470, alignment: .leading)
                KeyStripe().padding(.top, 4)
            }
            Spacer(minLength: 0)
            LiveScreen().frame(width: 372, height: 312)
        }
    }

    // MARK: The three parts

    private var consoleCard: some View {
        WelcomeCard(colour: Look.beige, symbol: "keyboard", title: "The Apple II",
                    blurb: "The II+, the IIe or the Enhanced IIe, timed to the cycle, with two disc drives, hard discs and a Mockingboard. Rewind when it goes wrong.") {
            CaseArt()
        } actions: {
            if let g = library.recent.first {
                Button { go { Machine.shared.open(g.url) } } label: {
                    Label("Play \(g.title)", systemImage: "play.fill").lineLimit(1).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
                .help("The last thing you played, from the start")
            }
            Button { let m = Machine.shared; m.openFile(); if m.isOn { go {} } } label: { Label("Open a Disc…", systemImage: "opticaldisc").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
                .help("WOZ, DSK, PO, NIB, 2MG or HDV, or a program: BAS, BIN or ASM")
            Button { go { Windows.open(.console) } } label: { Label("Switch On", systemImage: "power").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(Look.shade).controlSize(.large)
                .help("Straight to BASIC")
        }
    }

    private var gamesCard: some View {
        WelcomeCard(colour: Look.light, symbol: "books.vertical", title: "Game Library",
                    blurb: "Drag in your discs, or a whole folder of them, and they’re sorted, named and ready. With new programs to try, and a Top 25 to look out in the loft.") {
            CoverFan()
        } actions: {
            Button { go { Windows.open(.library) } } label: { Label("Browse Games", systemImage: "gamecontroller").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(Look.green).controlSize(.large)
        }
    }

    private var debugCard: some View {
        WelcomeCard(colour: .orange, symbol: "ladybug", title: "The Debugger",
                    blurb: "Step forwards, or backwards, through 6502 or BASIC. Watch memory, find the pictures in it, silence a voice, patch code as it runs, and see what’s eating the frame.") {
            CodeArt()
        } actions: {
            Button { go { Windows.open(.console); Windows.open(.basic) } } label: { Label("Edit BASIC", systemImage: "text.alignleft").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
            Button { go { Windows.open(.console); Windows.open(.debugger) } } label: { Label("Open the Debugger", systemImage: "hammer").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(.orange).controlSize(.large)
        }
    }

    // MARK: Explore

    private var explore: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Things to Try").font(.headline).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                ExploreTile(symbol: "brain", colour: .purple, title: "Let an AI drive", detail: "Connect an agent with MCP") { Windows.open(.agentSetup) }
                if let p = Included.all.first { ExploreTile(symbol: "display", colour: .orange, title: p.title, detail: p.detail) { if let u = p.url { go { Machine.shared.open(u) } } } }
                ExploreTile(symbol: "memorychip", colour: Look.beige, title: "Your own Apple II’s ROMs", detail: "Free ones are built in") { Windows.open(.roms) }
                ExploreTile(symbol: "gift", colour: Look.light, title: "What’s new in \(WhatsNew.version)", detail: "Everything in this version", badge: unseen ? "New" : nil) {
                    unseen = false
                    Windows.open(.whatsNew)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text("When MacApple2 opens, show").foregroundStyle(.secondary)
            Picker("When MacApple2 opens, show", selection: $launch) { ForEach(LaunchScreen.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
            Spacer()
            Text("Window ▸ Welcome to MacApple2 brings this back.").font(.callout).foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Pieces

private struct WelcomeCard<Art: View, Actions: View>: View {
    let colour: Color
    let symbol: String
    var fallback: String?
    let title: String
    let blurb: String
    @ViewBuilder var art: Art
    @ViewBuilder var actions: Actions
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            art.frame(height: 132).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 8) {
                Image(systemName: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil ? fallback ?? "square" : symbol).foregroundStyle(colour)
                Text(title).font(.title2.weight(.bold))
            }
            Text(blurb).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VStack(spacing: 8) { actions }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { RoundedRectangle(cornerRadius: 18).fill(.white.opacity(hovering ? 0.085 : 0.055)) }
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(LinearGradient(colors: [colour.opacity(hovering ? 0.9 : 0.45), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
        }
        .shadow(color: colour.opacity(hovering ? 0.35 : 0), radius: 22)
        .scaleEffect(hovering ? 1.012 : 1)
        .animation(.snappy(duration: 0.2), value: hovering)
        .onHover { hovering = $0 }
    }
}

private struct ExploreTile: View {
    let symbol: String, colour: Color, title: String, detail: String
    var badge: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title2).foregroundStyle(colour).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let badge { Text(badge).font(.caption.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 3).background(colour, in: Capsule()) }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(hovering ? 0.09 : 0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(colour.opacity(hovering ? 0.7 : 0), lineWidth: 1.5) }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
    }
}

private struct HomeBackground: View {
    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.075, blue: 0.065)
            RadialGradient(colors: [Look.beige.opacity(0.24), .clear], center: UnitPoint(x: 0.05, y: 0), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Look.green.opacity(0.4), .clear], center: UnitPoint(x: 1, y: 0.15), startRadius: 0, endRadius: 560)
            RadialGradient(colors: [Color.orange.opacity(0.08), .clear], center: UnitPoint(x: 0.5, y: 1.1), startRadius: 0, endRadius: 600)
        }
        .ignoresSafeArea()
    }
}

/// Some of the Apple II's keys.
struct KeyStripe: View {
    var body: some View {
        HStack(spacing: 5) {
            key("ESC", 34); key("TAB", 34); key("CONTROL", 66); key("A", 26); key("S", 26); key("RETURN", 58); key("RESET", 48, Look.shade)
        }.accessibilityHidden(true)
    }
    private func key(_ t: String, _ w: Double, _ c: Color = Look.key) -> some View {
        Text(t).font(.system(size: t.contains("\n") ? 6.5 : 9, weight: .bold)).foregroundStyle(.white.opacity(0.9)).multilineTextAlignment(.center)
            .frame(width: w, height: 26)
            .background(c.gradient, in: RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.18)) }
    }
}

/// The computer, two disc drives and a monitor, on a desk: our own drawing, and nobody's badge.
private struct CaseArt: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Look.beige.opacity(0.55), Look.dark.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { g, size in
                let across = 188.0, x = size.width / 2 - 127
                func fill(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ k: Color) { g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(k)) }
                func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double = 5) {
                    g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r),
                           with: .linearGradient(Gradient(colors: [Color(red: 0.88, green: 0.84, blue: 0.74), Color(red: 0.66, green: 0.61, blue: 0.51)]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + h)))
                }
                g.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 135, y: 110, width: 270, height: 14)), with: .color(.black.opacity(0.35)))
                // The monitor, with a listing on it.
                box(x + 26, 10, 136, 62, 7)
                fill(x + 35, 16, 92, 50, 6, Color(red: 0.03, green: 0.09, blue: 0.05))
                for (row, n) in [30.0, 52, 41, 58, 22].enumerated() {
                    fill(x + 42, 23 + Double(row) * 8, 8, 2.6, 0, Look.light)
                    fill(x + 54, 23 + Double(row) * 8, n, 2.6, 0, Look.light)
                }
                for i in 0..<3 { fill(x + 141.6, 22.6 + Double(i) * 13, 6.8, 6.8, 3.4, .black.opacity(0.3)) }
                // The case, with its keyboard at the front.
                box(x, 72, across, 44, 6)
                fill(x, 84, across, 1, 0, .black.opacity(0.12))
                fill(x + 18, 87, 130, 25, 3, .black.opacity(0.45))
                for row in 0..<3 { for k in 0..<13 { fill(x + 21 + Double(k) * 9.5 + Double(row), 89 + Double(row) * 5.7, 8.2, 4.7, 1.2, Look.key) } }
                fill(x + 48, 106.3, 66, 4.4, 1.2, Look.key)
                fill(x + 158, 100, 14, 5, 1.5, Color(red: 0.95, green: 0.95, blue: 0.9))
                // The drives.
                for (i, y) in [86.0, 55].enumerated() {
                    let left = x + across + 8
                    box(left, y, 58, 30, 4)
                    fill(left + 4, y + 5, 50, 20, 2, Color(white: 0.07))
                    fill(left + 8, y + 12, 42, 2.4, 0, Color(white: 0.3))
                    fill(left + 9.2, y + 18.7, 3.6, 3.6, 1.8, i == 0 ? .red : Color(red: 0.35, green: 0.1, blue: 0.09))
                }
            }
        }.accessibilityHidden(true)
    }
}

/// Some covers, fanned out: the user's own, or the Classics'.
private struct CoverFan: View {
    @State private var library = GameLibrary.shared
    var body: some View {
        ZStack {
            LinearGradient(colors: [Look.green.opacity(0.9), Look.light.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
            let mine = library.games.filter { library.cover($0) != nil }.prefix(5)
            ForEach(0..<5) { i in
                let place = Double(i) - 2
                Group {
                    if mine.count >= 5 { CoverView(game: mine[i]) } else { DrawnCover(classic: Classic.all[[6, 3, 0, 4, 2][i]]) }
                }
                .frame(width: 80, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                .rotationEffect(.degrees(place * 9), anchor: .bottom)
                .offset(x: place * 42, y: abs(place) * 7 + 6)
                .zIndex(-abs(place))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Code scrolling past a breakpoint.
private struct CodeArt: View {
    static let code = ["ldx #0", "next lda rows,x", "sta $26", "lda pages,x", "sta $27", "ldy #39", "copy lda (6),y", "sta ($26),y", "dey", "bpl copy", "inx", "bne next"]
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.8)) { c in
            let n = Int(c.date.timeIntervalSinceReferenceDate / 0.8)
            ZStack(alignment: .leading) {
                LinearGradient(colors: [Color.orange.opacity(0.36), Color.brown.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(0..<7) { row in
                        let i = (n + row) % Self.code.count
                        HStack(spacing: 8) {
                            Circle().fill(i == 5 ? Color.red : .clear).frame(width: 8, height: 8)
                            Text(String(format: "%04X", 0x6000 + i * 3)).foregroundStyle(.white.opacity(0.35))
                            Text(Self.code[i]).foregroundStyle(row == 3 ? Color.white : .white.opacity(0.85))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .background(row == 3 ? Look.green : .clear)
                    }
                }
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            }
        }
        .accessibilityHidden(true)
    }
}

/// An Apple II, really running: a program that comes with MacApple2, on a monitor.
struct LiveScreen: View {
    @State private var host: EmulatorHost?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { _ in
            if let i = host?.published.picture.image {
                Image(decorative: i, scale: 1).resizable().interpolation(.medium)
            } else { Color.black }
        }
        .overlay {
            Canvas { g, size in
                var y = 0.0
                while y < size.height { g.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.7)), with: .color(.black.opacity(0.28))); y += 2 }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.12), lineWidth: 1) }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 19).fill(LinearGradient(colors: [Look.beige, Look.shade], startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.6), radius: 18, y: 8))
        .shadow(color: Look.light.opacity(0.35), radius: 30)
        .accessibilityElement()
        .accessibilityLabel("An Apple II running one of the programs that come with MacApple2")
        .onAppear {
            guard host == nil, let u = Included.all.first?.url else { return }
            let c = A2()
            _ = try? c.command("options", ["rewind": false])
            _ = try? c.command("open", ["path": u.path])
            host = EmulatorHost(a2: c, sound: false)
        }
        .onDisappear { host?.shutDown(); host = nil }
    }
}

/// With the welcome screen as the opening screen, MacApple2's a place to
/// come back to: closing the last other window brings it back, and closing
/// that quits.
@MainActor
enum WelcomeReturn {
    static func start() {
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let title = (note.object as? NSWindow)?.title
            MainActor.assumeIsolated {
                guard LaunchScreen.preference == .welcome, !AppSettings.isSelfTest else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !NSApp.windows.contains(where: { $0.isVisible && !($0 is NSPanel) && $0.styleMask.contains(.titled) }) else { return }
                    if title == WelcomeScreen.title { NSApp.terminate(nil) } else { Windows.open(.welcome) }
                }
            }
        }
    }
}
