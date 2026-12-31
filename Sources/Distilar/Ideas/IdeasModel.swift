import Foundation
import Observation
import os

/// The ideas list behind ``DistilarIdeasView``: what the server last said,
/// and the votes on their way to it.
@MainActor
@Observable
final class IdeasModel {
    enum Phase: Equatable {
        /// The first list is on its way. The last one received may show.
        case loading
        case current
        /// The server gave no list. The last one received may show, with
        /// voting off.
        case stale
        /// ``Distilar/configure(projectKey:baseURL:)`` was never called.
        case notConfigured
    }

    private(set) var phase = Phase.loading
    /// The ideas as the server last gave them, in the order they show. A
    /// vote never moves one, so nothing slips from under a finger.
    private(set) var ideas: [Idea] = []
    var order = IdeaOrder.trending {
        didSet { arrange() }
    }
    /// Grows with each vote cast here, for the haptic.
    private(set) var taps = 0
    /// Whether a vote was just refused or lost, and went back to what it was.
    var voteFailed = false

    /// What the person last asked for, by idea, until the server has it.
    private var wanted: [Idea.ID: Bool] = [:]
    private var trending: [Idea.ID] = []
    /// Each idea's words, split once a list rather than at each letter typed.
    private var entries: [Idea.ID: IdeaSearch.Entry] = [:]

    @ObservationIgnored private let source: @MainActor () -> (client: IngestClient, person: Reporter)?
    @ObservationIgnored private let cache: IdeaCache
    @ObservationIgnored private let language: String?
    private static let logger = Logger(subsystem: "com.distilar.sdk", category: "ideas")

    init(
        cache: IdeaCache = .standard,
        language: String? = DeviceInfo.language(),
        source: @escaping @MainActor () -> (client: IngestClient, person: Reporter)? = { Runtime.shared.source }
    ) {
        self.cache = cache
        self.language = language
        self.source = source
    }

    /// The idea's count and the person's vote as they show: a vote on its
    /// way counts already.
    func vote(on idea: Idea) -> Vote {
        wanted[idea.id].map(idea.vote.changed(to:)) ?? idea.vote
    }

    /// Whether a vote for the idea is on its way.
    func isVoting(on id: Idea.ID) -> Bool {
        wanted[id] != nil
    }

    func idea(_ id: Idea.ID) -> Idea? {
        ideas.first { $0.id == id }
    }

    /// The ideas a search finds, the best matches first; all of them, in the
    /// list's order, when it is blank.
    func matches(_ search: String) -> [Idea] {
        IdeaSearch(search).results(in: ideas, entries: entries)
    }

    /// Asks the server for the list. Until it answers, the last one
    /// received shows.
    func load() async {
        guard let (client, person) = source() else {
            phase = .notConfigured
            return
        }
        let owner = IdeaCache.owner(client: client, person: person)
        if ideas.isEmpty, let saved = cache.ideas(of: owner) {
            show(saved)
        }
        do {
            let list = try await client.ideas(language: language, as: person)
            show(list)
            phase = .current
            cache.save(list, of: owner)
        } catch {
            // The view went away: this says nothing about the server.
            guard !Task.isCancelled else { return }
            if case .refused(let reason) = error {
                Self.logger.error("The server refused to list the ideas: \(reason, privacy: .public)")
            }
            phase = .stale
        }
    }

    /// Votes for the idea, or takes the vote back. It shows at once; the
    /// server hears of it in the background, even once the list is closed.
    func toggleVote(on id: Idea.ID) {
        guard phase != .stale, let idea = idea(id), let (client, person) = source() else { return }
        taps += 1
        let sending = isVoting(on: id)
        wanted[id] = !vote(on: idea).voted
        // One call at a time for an idea, so that the last tap wins.
        if !sending {
            Task { await sendVote(on: id, to: client, as: person) }
        }
    }

    private func sendVote(on id: Idea.ID, to client: IngestClient, as person: Reporter) async {
        // Taps while a call is out are caught up with after it.
        while let wants = wanted[id], let index = ideas.firstIndex(where: { $0.id == id }), ideas[index].voted != wants {
            do {
                let answer = try await client.vote(wants, for: id, as: person)
                guard let answer else {
                    // The idea left the list while it was open.
                    ideas.removeAll { $0.id == id }
                    break
                }
                // The list may have come again meanwhile.
                if let index = ideas.firstIndex(where: { $0.id == id }) {
                    ideas[index].vote = answer
                }
                guard answer.voted == wants else { break }
            } catch {
                if case .refused(let reason) = error {
                    Self.logger.error("The server refused a vote: \(reason, privacy: .public)")
                }
                voteFailed = true
                break
            }
        }
        wanted[id] = nil
        cache.save(trending.compactMap(idea), of: IdeaCache.owner(client: client, person: person))
    }

    private func show(_ list: [Idea]) {
        ideas = list
        trending = list.map(\.id)
        entries = Dictionary(list.map { ($0.id, IdeaSearch.Entry($0)) }) { first, _ in first }
        arrange()
    }

    private func arrange() {
        let rank = Dictionary(zip(trending, trending.indices)) { first, _ in first }
        ideas.sort { a, b in
            if a.isShipped != b.isShipped {
                return b.isShipped
            }
            switch order {
            case .top where a.votes != b.votes:
                return a.votes > b.votes
            case .newest where a.publishedAt != b.publishedAt:
                return a.publishedAt > b.publishedAt
            default:
                return (rank[a.id] ?? 0) < (rank[b.id] ?? 0)
            }
        }
    }
}
