import A2Kit
import CGtk
import Foundation

/// What the machine's parts are doing, at the debugger's side.
@MainActor
enum ChipsView {
    private static var d: DebuggerModel { Machine.shared.debugger }

    static func make() -> Widget {
        let video = FactsView(), rest = FactsView(), last = FactsView()
        // The memory map, 4K at a time.
        var map: [String] = []
        let memory = DrawingArea(width: 270, height: 18) { c, w, h in
            for (n, k) in map.enumerated() {
                let across = (w + 1) / 16, x = Double(n) * across
                c.paint(shade(k), 0.55)
                c.rectangle(x, 0, across - 1, h); c.fill()
                outlined(c, String(n, radix: 16).uppercased(), x + across / 2, h / 2)
            }
        }.accessibleLabel("The memory map")
        let over = MotionController()
        over.onMotion { x, _ in
            let n = Int(x / ((Double(memory.width) + 1) / 16))
            // (The fifth of $C000's is the slots': its bottom's always I/O.)
            if map.indices.contains(n) { memory.tooltip(n == 12 ? "$C000: I/O, and then \(map[n])" : "$\(String(n, radix: 16).uppercased())000: \(map[n])") }
        }
        memory.add(over)

        let box = Box(.vertical, spacing: 16) {
            Box(.vertical, spacing: 5) { Label("Video", style: "heading").xalign(0); video.box }
            Box(.vertical, spacing: 5) { Label("Switches", style: "heading").xalign(0); switches() }
            Box(.vertical, spacing: 5) { Label("Memory Map", style: "heading").xalign(0); memory; Label("Read from: grey is RAM, green auxiliary RAM, blue ROM, and orange a slot.", style: "caption", "dim-label").xalign(0).wrap() }
            Box(.vertical, spacing: 5) { Label("Sound", style: "heading").xalign(0); Label("Click a voice to silence it.", style: "caption", "dim-label").xalign(0); voices() }
            rest.box
            last.box
        }
        box.track {
            _ = d.hardwareNumber
            let h = d.hardware, v = part(h, "video")
            map = h["memory"] as? [String] ?? []
            memory.queueDraw()
            video.show(Hardware.video(v))
            rest.show(Hardware.sound(h))
            last.show(Hardware.rest(h))
        }
        box.onMap { d.wantsHardware = true; d.refresh() }
        box.onUnmap { d.wantsHardware = false }
        return ScrolledWindow(box.margin(14), horizontal: GTK_POLICY_NEVER)
    }

    private static func shade(_ k: String) -> Paint {
        switch k {
        case "RAM": Paint(0.55, 0.55, 0.55)
        case "Auxiliary RAM": Ink.green
        case "Language card": Ink.teal
        case "Auxiliary language card": Ink.purple
        case "ROM": Ink.blue
        default: Ink.orange
        }
    }
    /// White on whatever's behind it, in the middle of there.
    private static func outlined(_ c: Cairo, _ s: String, _ x: Double, _ y: Double) {
        let size = c.measure(s, font: "Sans Bold 7")
        for (dx, dy, shade) in [(1.0, 0.0, 0.0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1)] {
            c.color(shade, shade, shade, shade == 0 ? 0.6 : 1)
            c.text(s, x: x - size.width / 2 + dx, y: y - size.height / 2 + dy, font: "Sans Bold 7")
        }
    }

    /// The soft switches, lit when they're on. (A II+ has fewer than a IIe.)
    private static func switches() -> Widget {
        let grid = Grid(rowSpacing: 3, columnSpacing: 12)
        var names: [String] = [], lamps: [(DrawingArea, Label)] = [], on: [Bool] = []
        grid.track {
            _ = d.hardwareNumber
            let all = d.hardware["switches"] as? [JSON] ?? [], new = all.map { $0["name"] as? String ?? "" }
            on = all.map { yes($0["on"]) }
            if new != names {
                names = new
                grid.removeAll()
                lamps = []
                for (i, s) in all.enumerated() {
                    let lamp = DrawingArea(width: 9, height: 9) { c, w, h in
                        let lit = on.indices.contains(i) && on[i]
                        c.paint(lit ? Ink.green : Paint(0.5, 0.5, 0.5), lit ? 1 : 0.4)
                        c.circle(w / 2, h / 2, radius: 4)
                        c.fill()
                    }.align(vertical: GTK_ALIGN_CENTER)
                    let l = Label(new[i], style: "caption").xalign(0)
                    lamps.append((lamp, l))
                    grid.attach(Box(.horizontal, spacing: 6) { lamp; l }.tooltip("\(s["text"] as? String ?? "") ($\(hex4(u32(s["address"]))))"), column: Int32(i % 3), row: Int32(i / 3))
                }
            }
            for (i, l) in lamps.enumerated() where on.indices.contains(i) { l.0.queueDraw(); l.1.setStyle("dim-label", !on[i]); l.1.accessibleLabel("\(names[i]) \(on[i] ? "on" : "off")") }
        }
        return grid
    }

    /// The speaker and the Mockingboard's six, each a button to silence it.
    private static func voices() -> Widget {
        let row = Box(.horizontal, spacing: 2).homogeneous()
        for n in A2.voices.indices {
            var level = 0.0, off = false
            let meter = DrawingArea(width: 30, height: 40) { _, _, _ in }
            meter.setDraw { [unowned meter] c, w, h in
                c.foreground(of: meter, alpha: 0.1)
                c.roundedRectangle(0, 0, w, h, radius: 4)
                c.fill()
                let high = h * min(1, level)
                guard high > 0.5 else { return }
                c.paint(off ? Paint(0.5, 0.5, 0.5) : Ink.green)
                c.roundedRectangle(0, h - high, w, high, radius: min(4, high / 2))
                c.fill()
            }
            let name = Label(n == 0 ? "Spkr" : A2.voices[n], style: "caption-heading"), note = Label("", style: "caption", "dim-label")
            let b = Button(child: Box(.vertical, spacing: 3) { meter; name; note }) { d.run("options", ["mutedChannels": (d.hardware["mutedChannels"] as? Int ?? 0) ^ 1 << n]) }.style("flat", "light")
            b.track {
                _ = d.hardwareNumber
                let l = Machine.shared.host?.published.levels ?? []
                level = l.indices.contains(n) ? Double(l[n]) : 0
                off = (d.hardware["mutedChannels"] as? Int ?? 0) >> n & 1 != 0
                name.setStyle("off", off)
                note.text = n == 0 ? "" : Hardware.hertz(d.hardware, n - 1)
                // (There are none without a Mockingboard.)
                b.isVisible = n == 0 || d.hardware["mockingboard"] is JSON
                b.accessibleLabel("\(n == 0 ? "The speaker" : "Voice " + A2.voices[n]), \(off ? "silenced" : "heard")")
                b.tooltip(n == 0 ? "The speaker" : "Voice \(A2.voices[n]): the Mockingboard’s \(n < 4 ? "first" : "second") chip, on the \(n < 4 ? "left" : "right")")
                meter.queueDraw()
            }
            row.append(b)
        }
        return row
    }

    private static func part(_ h: JSON, _ k: String) -> JSON { h[k] as? JSON ?? [:] }
    private static func yes(_ v: Any?) -> Bool { v as? Bool ?? false }
}
