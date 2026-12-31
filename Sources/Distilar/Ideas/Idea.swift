import Foundation

/// An idea people can vote for, as GET /v1/ideas gives it.
struct Idea: Codable, Sendable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var description: String
    /// The stage's name on the server. A later server may know others.
    var stage: String
    var votes: Int
    var voted: Bool
    /// An RFC 3339 time in UTC, kept as text: it only sorts the list, and
    /// such texts sort as their times do.
    var publishedAt: String
    /// What people may type to find it, besides its text: searched, never
    /// shown. An older server, or list saved before, has none.
    var searchWords: [String]?

    enum CodingKeys: String, CodingKey {
        case id, title, description, stage, votes, voted
        case publishedAt = "published_at"
        case searchWords = "search_words"
    }

    var isShipped: Bool { stage == IdeaStage.shipped.rawValue }

    var vote: Vote {
        get { Vote(votes: votes, voted: voted) }
        set { (votes, voted) = (newValue.votes, newValue.voted) }
    }
}

/// How many people want an idea, and whether this one does: the answer to
/// PUT and DELETE /v1/ideas/{id}/vote.
struct Vote: Codable, Sendable, Equatable {
    var votes: Int
    var voted: Bool

    /// The vote as it will be once the server knows what the person wants.
    func changed(to wants: Bool) -> Vote {
        guard wants != voted else { return self }
        return Vote(votes: max(0, votes + (wants ? 1 : -1)), voted: wants)
    }
}

/// How far along an idea is.
enum IdeaStage: String, CaseIterable, Sendable {
    case underReview = "under_review"
    case planned
    case inProgress = "in_progress"
    case shipped
}

/// How the list is sorted. Shipped ideas come last in each.
enum IdeaOrder: CaseIterable, Identifiable, Sendable {
    /// The server's own order: the most votes in the last two weeks.
    case trending
    case top
    case newest

    var id: Self { self }
}
