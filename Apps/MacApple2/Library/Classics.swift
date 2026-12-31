import Foundation

/// MacApple2's Top 25: what to look out in the loft. It's a guide, not a
/// shop: each lights up when your own copy of it is in the library.
struct Classic: Identifiable, Hashable {
    let rank: Int
    let title: String
    let year: Int
    let publisher: String
    let genre: String
    let blurb: String
    let hue: Double
    var id: Int { rank }

    static func matching(title: String) -> Classic? {
        let plain = { (s: String) in s.lowercased().replacingOccurrences(of: #"\((side|disc|disk|part).*"#, with: "", options: .regularExpression).replacingOccurrences(of: "^the ", with: "", options: .regularExpression).filter { $0.isLetter || $0.isNumber || $0 == "+" } }
        let t = plain(title)
        return all.first { plain($0.title) == t }
    }

    static let all: [Classic] = [
        .init(rank: 1, title: "Lode Runner", year: 1983, publisher: "Brøderbund", genre: "Platform", blurb: "Doug Smith’s hundred and fifty levels of ladders, gold and guards who can be tricked into holes. Then you make your own.", hue: 0.12),
        .init(rank: 2, title: "Ultima IV: Quest of the Avatar", year: 1985, publisher: "Origin", genre: "Role-playing", blurb: "Richard Garriott asked what being a hero means, and built eight virtues, a whole land and a conscience to find out.", hue: 0.62),
        .init(rank: 3, title: "Karateka", year: 1984, publisher: "Brøderbund", genre: "Fighting", blurb: "Jordan Mechner’s student project: film cuts, a long corridor and a princess it’s wise to bow to, or at least not to threaten.", hue: 0.04),
        .init(rank: 4, title: "The Oregon Trail", year: 1985, publisher: "MECC", genre: "Education", blurb: "A wagon, some oxen, a rifle and two thousand miles. A generation learned to spell dysentery.", hue: 0.09),
        .init(rank: 5, title: "Prince of Persia", year: 1989, publisher: "Brøderbund", genre: "Platform", blurb: "Mechner again, with his brother running and jumping for the camera. It moved like nothing else on an eight-bit machine.", hue: 0.56),
        .init(rank: 6, title: "Wizardry: Proving Grounds of the Mad Overlord", year: 1981, publisher: "Sir-Tech", genre: "Role-playing", blurb: "Six adventurers, ten levels of wire-frame dungeon and squared paper. What’s dead there may well stay dead.", hue: 0.76),
        .init(rank: 7, title: "Choplifter", year: 1982, publisher: "Brøderbund", genre: "Action", blurb: "Dan Gorlin’s helicopter: fly over, land gently, and bring sixty-four people home. Gently.", hue: 0.58),
        .init(rank: 8, title: "Where in the World Is Carmen Sandiego?", year: 1985, publisher: "Brøderbund", genre: "Education", blurb: "Chase a gang round the globe with an almanac on your knee.", hue: 0.0),
        .init(rank: 9, title: "Castle Wolfenstein", year: 1981, publisher: "Muse", genre: "Stealth", blurb: "Silas Warner made sneaking past the guards as good as shooting them. They shout, too, through the speaker.", hue: 0.66),
        .init(rank: 10, title: "Zork I", year: 1980, publisher: "Infocom", genre: "Adventure", blurb: "A white house, a mailbox and a great underground empire, all in words.", hue: 0.33),
        .init(rank: 11, title: "Robotron: 2084", year: 1983, publisher: "Atarisoft", genre: "Shoot ’em up", blurb: "Save the last human family. Everything on the screen is against it, and there’s always more of everything.", hue: 0.92),
        .init(rank: 12, title: "Sneakers", year: 1981, publisher: "Sirius", genre: "Shoot ’em up", blurb: "Mark Turmell’s waves of things that stamp, swoop and smile.", hue: 0.46),
        .init(rank: 13, title: "Mystery House", year: 1980, publisher: "On-Line Systems", genre: "Adventure", blurb: "Roberta and Ken Williams’s seven suspects, and the first adventure to have pictures.", hue: 0.7),
        .init(rank: 14, title: "Pinball Construction Set", year: 1983, publisher: "Electronic Arts", genre: "Creative", blurb: "Bill Budge gave everybody the bumpers, the wires and a hammer.", hue: 0.15),
        .init(rank: 15, title: "Taipan!", year: 1982, publisher: "Mega Micro Computers", genre: "Strategy", blurb: "Buy low in Hong Kong, sell high in Manila, and don’t borrow from Elder Brother Wu.", hue: 0.02),
        .init(rank: 16, title: "Apple Panic", year: 1981, publisher: "Brøderbund", genre: "Platform", blurb: "Dig holes, wait, and hit them on the head. It’s where a good many platform games began.", hue: 0.3),
        .init(rank: 17, title: "Swashbuckler", year: 1982, publisher: "Datamost", genre: "Fighting", blurb: "One on one with swords, below decks and then ashore, among rats, snakes and a scorpion.", hue: 0.08),
        .init(rank: 18, title: "Beyond Castle Wolfenstein", year: 1984, publisher: "Muse", genre: "Stealth", blurb: "The same corridors, with passes to show, bribes to offer and a bomb in a briefcase.", hue: 0.64),
        .init(rank: 19, title: "Ali Baba and the Forty Thieves", year: 1981, publisher: "Quality Software", genre: "Role-playing", blurb: "Stuart Smith’s palace full of treasure and thieves, for as many friends as will take turns.", hue: 0.13),
        .init(rank: 20, title: "Rescue Raiders", year: 1984, publisher: "Sir-Tech", genre: "Action", blurb: "Helicopters, tanks, engineers and a front line to push: a war to be fought from the side.", hue: 0.26),
        .init(rank: 21, title: "Conan: Hall of Volta", year: 1984, publisher: "Datasoft", genre: "Platform", blurb: "Seven rooms of lava, bats and a boomerang of a sword.", hue: 0.05),
        .init(rank: 22, title: "Aztec", year: 1982, publisher: "Datamost", genre: "Action adventure", blurb: "Paul Stephenson’s temple. Search the bones, light the dynamite, and run.", hue: 0.1),
        .init(rank: 23, title: "Stellar 7", year: 1984, publisher: "Penguin", genre: "Shoot ’em up", blurb: "Damon Slye’s wire-frame tanks, seven systems and a cloak.", hue: 0.5),
        .init(rank: 24, title: "The Bard’s Tale", year: 1985, publisher: "Electronic Arts", genre: "Role-playing", blurb: "Michael Cranford’s Skara Brae: snow at the gates, songs that work as spells, and ninety-nine berserkers, four times.", hue: 0.8),
        .init(rank: 25, title: "Sabotage", year: 1981, publisher: "On-Line Systems", genre: "Shoot ’em up", blurb: "Mark Allen’s gun, helicopters and parachutes. Let four land on one side, and they climb.", hue: 0.4),
    ]
}
