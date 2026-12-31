import A2Kit
import CGtk
import Foundation

/// Which Apple II it is, and what's plugged into it.
@MainActor
enum HardwareWindow {
    private static var s: AppSettings { .shared }
    private static var m: Machine { .shared }

    static func make() -> Window { toolWindow("Hardware", 600, 780, page()) }

    /// (It's a page of Preferences too.)
    static func page() -> Widget {
        let changed = { m.hardwareChanged() }
        let roms = ActionRow("ROMs").suffix(Button("Choose…") { Windows.open(.roms) }.align(vertical: GTK_ALIGN_CENTER))
        roms.track { _ = (s.romsNumber, s.roms, s.model); roms.subtitle = "BASIC and Monitor: \(ROMs.shared.summary(.machine))" }
        let model = SettingsWindow.pick("Model", " ", Model.allCases.map { ($0, $0.name) }, \.model) {
            if !ROMs.shared.canBe(s.model) {
                s.model = .enhanced
                return Ask.tell("The first Apple II needs a ROM of yours", "\(App.name) hasn’t a free one with Integer BASIC. Add your own in the ROMs window, and choose it again.")
            }
            changed()
        }
        model.track { model.subtitle = s.model.detail }
        let apple = SettingsWindow.toggle("Mouse", " ", \.mouseCard, changed)
        apple.track { apple.subtitle = "A mouse card, in slot 2." + (ROMs.has("mouse") ? "" : " It hasn’t a ROM yet, so programs won’t find it.") + (s.mouse == .mouse ? "" : " Choose below that the computer’s mouse works it.") }
        return PreferencesPage {
            PreferencesGroup(description: "Any change to the machine or its slots switches the Apple II off and on again.") {
                model
                SettingsWindow.pick("Video", "Europe’s ran a little slower, at 50 frames a second.", [(false, "NTSC, 60 frames a second"), (true, "PAL, 50 frames a second")], \.pal, changed)
                roms
            }
            PreferencesGroup(title: "In the Slots", description: "There are always two disc drives in slot 6, and slot 7’s for hard discs.") {
                SettingsWindow.toggle("Printer", "In slot 1, and its paper comes out in the Print Centre: PR#1, and PR#0 to stop.", \.printer, changed)
                apple
                SettingsWindow.toggle("Mockingboard", "In slot 4: six more voices, in stereo, for the games and music that know of it.", \.mockingboard, changed)
                SettingsWindow.toggle("Clock", "In slot 5, so that ProDOS knows the date and time.", \.clock, changed)
            }
            PreferencesGroup {
                SettingsWindow.pick("Monitor", nil, Monitor.allCases.map { ($0, $0.name) }, \.monitor) { m.optionsChanged() }
                SettingsWindow.mouse("For the mouse, click the picture to give it to the Apple II, and Alt+Ctrl+M takes it back.")
            }
        }
    }
}
