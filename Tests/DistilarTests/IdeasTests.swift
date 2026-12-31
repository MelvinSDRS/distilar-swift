import Foundation
import Testing
@testable import Distilar

/// A model that asks `server`, with a cache file of its own.
@MainActor
private struct IdeasFixture {
    let model: IdeasModel
    let cache: IdeaCache

    init(_ server: some Transport, cache: IdeaCache? = nil, user: String? = nil, language: String? = "fr") {
        let cache = cache ?? IdeaCache(
            file: FileManager.default.temporaryDirectory.appending(path: "distilar-tests/\(UUID())/ideas.json")
        )
        self.cache = cache
        let client = IngestClient(baseURL: URL(string: "https://distilar.test")!, projectKey: "dpk_test", transport: server)
        model = IdeasModel(cache: cache, language: language) {
            (client, Reporter(installID: "install-1", userID: user))
        }
    }

    /// Lets the votes on their way arrive.
    func settle(_ id: UUID) async throws {
        for _ in 0..<200 where model.isVoting(on: id) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!model.isVoting(on: id))
    }

    var titles: [String] { model.ideas.map(\.title) }
}

private let dark = UUID(), export = UUID(), widget = UUID(), trakt = UUID()

private func idea(
    _ id: UUID, _ title: String, votes: Int, voted: Bool = false, stage: String = "under_review",
    published: String = "2026-12-30T10:00:00Z"
) -> String {
    """
    {"id":"\(id.uuidString.lowercased())","title":"\(title)","description":"Décrit \(title)","stage":"\(stage)",
     "votes":\(votes),"voted":\(voted),"published_at":"\(published)"}
    """
}

private func list(_ ideas: String...) -> FakeServer.Reply {
    .status(200, json: #"{"ideas":[\#(ideas.joined(separator: ","))]}"#)
}

private func vote(_ votes: Int, _ voted: Bool) -> FakeServer.Reply {
    .status(200, json: #"{"votes":\#(votes),"voted":\#(voted)}"#)
}

@MainActor
struct IdeasTests {
    @Test func theListIsAskedForInTheAppsLanguageAndAsThePerson() async throws {
        let server = FakeServer([list(idea(dark, "Mode sombre", votes: 3, voted: true))])
        let fixture = IdeasFixture(server, user: "user-7", language: "pt-PT")

        await fixture.model.load()

        #expect(fixture.model.phase == .current)
        let shown = try #require(fixture.model.ideas.first)
        #expect(shown.id == dark && shown.title == "Mode sombre" && shown.vote == Vote(votes: 3, voted: true))
        let request = try #require(await server.requests.first)
        #expect(request.method == "GET" && request.path == "/v1/ideas" && request.query == "locale=pt-PT")
        #expect(request.headers["Distilar-Install-Id"] == "install-1")
        #expect(request.headers["Distilar-User-Id"] == "user-7")
        #expect(request.headers["Authorization"] == "Bearer dpk_test")
    }

    @Test func aVoteShowsAtOnceThenAsTheServerCountsIt() async throws {
        let server = FakeServer([list(idea(dark, "Dark", votes: 3)), vote(5, true)], latency: .milliseconds(20))
        let fixture = IdeasFixture(server)
        await fixture.model.load()

        fixture.model.toggleVote(on: dark)
        #expect(fixture.model.vote(on: fixture.model.ideas[0]) == Vote(votes: 4, voted: true))
        try await fixture.settle(dark)

        // Someone else voted meanwhile.
        #expect(fixture.model.vote(on: fixture.model.ideas[0]) == Vote(votes: 5, voted: true))
        let request = try #require(await server.requests.last)
        #expect(request.method == "PUT" && request.path == "/v1/ideas/\(dark.uuidString.lowercased())/vote")
        #expect(request.headers["Distilar-Install-Id"] == "install-1" && request.body.isEmpty)
    }

    @Test func tappingTwiceQuicklyEndsOnTheLastTap() async throws {
        let server = FakeServer([list(idea(dark, "Dark", votes: 3)), vote(4, true), vote(3, false)], latency: .milliseconds(20))
        let fixture = IdeasFixture(server)
        await fixture.model.load()

        fixture.model.toggleVote(on: dark)
        while await server.requests.count < 2 {
            await Task.yield()
        }
        fixture.model.toggleVote(on: dark)
        #expect(fixture.model.vote(on: fixture.model.ideas[0]) == Vote(votes: 3, voted: false))
        try await fixture.settle(dark)

        #expect(fixture.model.ideas[0].vote == Vote(votes: 3, voted: false))
        #expect(await server.requests.map(\.method) == ["GET", "PUT", "DELETE"])

        // Two taps before the first call leaves need none.
        fixture.model.toggleVote(on: dark)
        fixture.model.toggleVote(on: dark)
        try await fixture.settle(dark)
        #expect(await server.requests.count == 3)
    }

    @Test func aVoteThatCannotGoGoesBackAndSaysSo() async throws {
        let server = FakeServer([list(idea(dark, "Dark", votes: 3, voted: true)), .offline])
        let fixture = IdeasFixture(server)
        await fixture.model.load()

        fixture.model.toggleVote(on: dark)
        #expect(fixture.model.vote(on: fixture.model.ideas[0]) == Vote(votes: 2, voted: false))
        try await fixture.settle(dark)

        #expect(fixture.model.vote(on: fixture.model.ideas[0]) == Vote(votes: 3, voted: true))
        #expect(fixture.model.voteFailed)
    }

    @Test func anIdeaUnpublishedMeanwhileLeavesTheList() async throws {
        let server = FakeServer([
            list(idea(dark, "Dark", votes: 3), idea(export, "Export", votes: 1)), .problem(404, "no such idea"),
        ])
        let fixture = IdeasFixture(server)
        await fixture.model.load()

        fixture.model.toggleVote(on: dark)
        try await fixture.settle(dark)

        #expect(fixture.titles == ["Export"])
        #expect(!fixture.model.voteFailed)
    }

    @Test func withNoConnectionTheLastListShowsAndVotingIsOff() async throws {
        let first = IdeasFixture(FakeServer([list(idea(dark, "Dark", votes: 3)), vote(4, true)]))
        await first.model.load()
        first.model.toggleVote(on: dark)
        try await first.settle(dark)

        let server = FakeServer([.offline, list(idea(dark, "Dark", votes: 6, voted: true))])
        let later = IdeasFixture(server, cache: first.cache)
        await later.model.load()

        #expect(later.model.phase == .stale)
        #expect(later.model.ideas.map(\.vote) == [Vote(votes: 4, voted: true)])
        later.model.toggleVote(on: dark)
        #expect(!later.model.isVoting(on: dark))
        #expect(await server.requests.count == 1)

        await later.model.load()
        #expect(later.model.phase == .current)
        #expect(later.model.ideas.map(\.votes) == [6])
    }

    @Test func aListIsNotShownToSomeoneElse() async throws {
        let first = IdeasFixture(FakeServer([list(idea(dark, "Dark", votes: 3, voted: true))]), user: "user-7")
        await first.model.load()

        let other = IdeasFixture(FakeServer([.offline]), cache: first.cache, user: "user-8")
        await other.model.load()

        #expect(other.model.phase == .stale)
        #expect(other.model.ideas.isEmpty)
        let saved = try String(contentsOf: first.cache.file, encoding: .utf8)
        #expect(!saved.contains("user-7") && !saved.contains("dpk_test"))
    }

    @Test func aRefusedKeyShowsNoList() async {
        let fixture = IdeasFixture(FakeServer([.problem(401, "unknown project key")]))
        await fixture.model.load()
        #expect(fixture.model.phase == .stale && fixture.model.ideas.isEmpty)
    }

    @Test func beforeConfigureTheListSaysSo() async {
        let model = IdeasModel(cache: IdeaCache(file: URL(filePath: "/dev/null"))) { nil }
        await model.load()
        #expect(model.phase == .notConfigured)
    }

    @Test func eachOrderKeepsShippedIdeasLast() async throws {
        let server = FakeServer([
            list(
                idea(dark, "Dark", votes: 2, published: "2026-12-01T10:00:00Z"),
                idea(export, "Export", votes: 9, published: "2026-12-02T10:00:00.5Z"),
                idea(widget, "Widget", votes: 5, published: "2026-12-30T10:00:00.090767Z"),
                idea(trakt, "Trakt", votes: 40, stage: "shipped", published: "2026-12-31T10:00:00Z")
            ),
            vote(10, true),
        ])
        let fixture = IdeasFixture(server)
        await fixture.model.load()
        #expect(fixture.titles == ["Dark", "Export", "Widget", "Trakt"])

        fixture.model.order = .top
        #expect(fixture.titles == ["Export", "Widget", "Dark", "Trakt"])
        fixture.model.order = .newest
        #expect(fixture.titles == ["Widget", "Export", "Dark", "Trakt"])

        // A vote that would put an idea first leaves it where it is.
        fixture.model.order = .top
        fixture.model.toggleVote(on: dark)
        try await fixture.settle(dark)
        #expect(fixture.titles == ["Export", "Widget", "Dark", "Trakt"])
        fixture.model.order = .trending
        #expect(fixture.titles == ["Dark", "Export", "Widget", "Trakt"])
    }

    @Test func aSearchIgnoresCaseAndAccents() async {
        let server = FakeServer([list(idea(dark, "Thème foncé", votes: 1), idea(export, "Export", votes: 1))])
        let fixture = IdeasFixture(server)
        await fixture.model.load()

        #expect(fixture.model.matches("theme FONCE").map(\.id) == [dark])
        #expect(fixture.model.matches("decrit").count == 2)
        #expect(fixture.model.matches("  ").count == 2)
        #expect(fixture.model.matches("widget").isEmpty)
    }

    @Test func aStageFromALaterServerDoesNotBreakTheList() async {
        let fixture = IdeasFixture(FakeServer([list(idea(dark, "Dark", votes: 1, stage: "in_beta"))]))
        await fixture.model.load()
        #expect(fixture.titles == ["Dark"])
        #expect(IdeaStage(rawValue: fixture.model.ideas[0].stage) == nil)
    }
}
