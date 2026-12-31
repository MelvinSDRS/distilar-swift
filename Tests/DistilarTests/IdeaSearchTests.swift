import Foundation
import Testing
@testable import Distilar

/// Glane Android searches the same way and runs the same cases.
struct IdeaSearchTests {
    private static let ideas = [
        idea("dark", "Mode sombre", "Passe l'app en couleurs sombres.", ["nuit", "thème noir", "dark mode"]),
        idea("export", "Export", "Télécharge tes listes en CSV.", nil),
        idea("voice", "Reviews vocales", "Dis à voix haute ce que tu as pensé d'un film.", ["dictée", "micro"]),
        idea("lists", "Listes personnalisées et partagées", "Crée tes propres listes, seul ou à plusieurs.", ["collection"]),
        idea("dark-ja", "ダークモード", "夜に見やすい配色。", ["夜間"]),
        idea("grid-pl", "Udostępnij siatkę", "Zrób ładny obraz.", []),
    ]

    @Test(arguments: [
        ("SOMBRE mode", ["dark"]), // in any order
        ("somb", ["dark"]), // begun
        ("theme", ["dark"]), // a search word, without its accent
        ("dictee", ["voice"]),
        ("persnonalisées", ["lists"]), // two letters swapped
        ("vocalles", ["voice"]), // one too many
        ("colection", ["lists"]), // one missing
        ("listes", ["lists", "export"]), // the title before the description
        ("mode pour la nuit", ["dark"]), // a small word it does not hold
        ("mode hors ligne", []), // too little of it
        ("piste", []), // another word, not a typo
        ("dak", []), // too short to forgive
        ("モード", ["dark-ja"]), // inside a word
        ("ladny", ["grid-pl"]),
        ("d'un film !", ["voice"]),
        ("nothing", []),
    ])
    func finds(_ search: String, _ expected: [String]) {
        #expect(IdeaSearch(search).results(in: Self.ideas, entries: [:]).map(\.stage) == expected)
    }

    @Test(arguments: ["", "  ", "…"])
    func aSearchWithoutAWordShowsTheWholeList(_ search: String) {
        #expect(IdeaSearch(search).results(in: Self.ideas, entries: [:]) == Self.ideas)
    }

    /// The name stands in for the stage, which a search never reads.
    private static func idea(_ name: String, _ title: String, _ description: String, _ words: [String]?) -> Idea {
        Idea(
            id: UUID(), title: title, description: description, stage: name, votes: 0, voted: false,
            publishedAt: "2026-12-30T10:00:00Z", searchWords: words
        )
    }
}
