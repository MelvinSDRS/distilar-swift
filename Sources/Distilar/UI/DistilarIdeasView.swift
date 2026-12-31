import Network
import SwiftUI

/// The ideas you published for your app, which its users vote for, and a
/// button to suggest another with ``DistilarFeedbackForm``.
///
/// Push it on your navigation stack: it has a title, a toolbar and a search
/// field, and no stack of its own. It takes your app's tint. With no
/// connection it shows the last list received, with voting off.
public struct DistilarIdeasView: View {
    @State private var model = IdeasModel()
    @State private var search = ""
    @State private var opened: Idea?
    @State private var suggesting = false

    public init() {}

    public var body: some View {
        let shown = model.matches(search)
        List {
            if !model.ideas.isEmpty {
                Section {
                    ForEach(shown) { idea in
                        IdeaRow(idea: idea, model: model) { opened = idea }
                    }
                } header: {
                    if model.phase == .stale {
                        note("The list could not be refreshed. Voting is off until it is.", icon: "wifi.exclamationmark")
                    } else if search.isEmpty {
                        note("Vote for what you would like to see next. If it is not here, suggest it with +.")
                    }
                }
            }
        }
        .overlay { placeholder(noMatch: shown.isEmpty) }
        .navigationTitle(Text("Ideas", bundle: .module))
        .toolbar { toolbar }
        .searchable(text: $search, prompt: Text("Search Ideas", bundle: .module))
        .refreshable { await model.load() }
        .task {
            await model.load()
            // A list that could not come does once there is a connection.
            for await path in NWPathMonitor() where path.status == .satisfied && model.phase == .stale {
                await model.load()
            }
        }
        .sheet(isPresented: $suggesting) { DistilarFeedbackForm(kind: .feature) }
        .sheet(item: $opened) { IdeaDetail(opened: $0, model: model) }
        // An open idea shows its own alert: this view cannot, under a sheet.
        .voteAlert(model, isActive: opened == nil)
        .sensoryFeedback(.impact(weight: .light), trigger: model.taps)
    }

    private func note(_ text: LocalizedStringKey, icon: String? = nil) -> some View {
        Group {
            if let icon {
                Label { Text(text, bundle: .module) } icon: { Image(systemName: icon) }
            } else {
                Text(text, bundle: .module)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .textCase(nil)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func placeholder(noMatch: Bool) -> some View {
        if !model.ideas.isEmpty {
            if noMatch {
                ContentUnavailableView {
                    Label { Text("No Matching Ideas", bundle: .module) } icon: { Image(systemName: "magnifyingglass") }
                } actions: {
                    Button { suggesting = true } label: { Text("Suggest a Feature", bundle: .module) }
                }
            }
        } else {
            switch model.phase {
            case .loading:
                ProgressView()
            case .current:
                ContentUnavailableView {
                    Label { Text("No Ideas Yet", bundle: .module) } icon: { Image(systemName: "lightbulb") }
                } actions: {
                    Button { suggesting = true } label: { Text("Suggest a Feature", bundle: .module) }
                }
            case .stale:
                ContentUnavailableView {
                    Label { Text("Ideas Could Not Be Loaded", bundle: .module) } icon: { Image(systemName: "wifi.exclamationmark") }
                } description: {
                    Text("Check your connection, then try again.", bundle: .module)
                } actions: {
                    Button { Task { await model.load() } } label: { Text("Try Again", bundle: .module) }
                }
            case .notConfigured:
                ContentUnavailableView {
                    Label { Text("Ideas Could Not Be Loaded", bundle: .module) } icon: { Image(systemName: "lightbulb.slash") }
                } description: {
                    Text("Feedback is not set up in this app yet.", bundle: .module)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker(selection: $model.order) {
                    ForEach(IdeaOrder.allCases) { $0.title }
                } label: {
                    Text("Sort By", bundle: .module)
                }
            } label: {
                Label { Text("Sort By", bundle: .module) } icon: { Image(systemName: "arrow.up.arrow.down") }
            }
            .accessibilityIdentifier("distilar.sort")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { suggesting = true } label: {
                Label { Text("Suggest a Feature", bundle: .module) } icon: { Image(systemName: "plus") }
            }
            .accessibilityIdentifier("distilar.suggest")
        }
    }
}

/// One idea in the list: its vote button, and what opens the rest of it.
private struct IdeaRow: View {
    let idea: Idea
    let model: IdeasModel
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        BesideVote {
            VoteButton(idea: idea, model: model)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(idea.title)
                        .font(.headline)
                    Text(idea.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    StageLabel(stage: idea.stage)
                        .padding(.top, 2)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("distilar.idea")
            // Or the separator starts under the vote count, a text too.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .padding(.vertical, 4)
    }
}

/// Puts a vote button beside an idea's text, or above it at the largest
/// text sizes, where the button would leave the text no room.
private struct BesideVote<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout { content }
    }
}

/// The whole of one idea.
private struct IdeaDetail: View {
    /// The idea as it was when it opened, for when it leaves the list.
    let opened: Idea
    let model: IdeasModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let idea = model.idea(opened.id) ?? opened
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BesideVote {
                        VoteButton(idea: idea, model: model)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(idea.title)
                                .font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                            StageLabel(stage: idea.stage)
                        }
                    }
                    Text(idea.description)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("Done", bundle: .module) }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .voteAlert(model)
    }
}

/// Votes for an idea, or takes the vote back, and shows how many people
/// want it.
private struct VoteButton: View {
    let idea: Idea
    let model: IdeasModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let vote = model.vote(on: idea)
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { model.toggleVote(on: idea.id) }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: vote.voted ? "arrowtriangle.up.fill" : "arrowtriangle.up")
                    .font(.footnote)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                Text(vote.votes, format: .number.notation(.compactName))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(vote.votes)))
            }
            .legible(onTint: vote.voted)
            .padding(.horizontal, 8)
            .frame(minWidth: 50, minHeight: 54)
            .background(
                vote.voted ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary),
                in: .rect(cornerRadius: 12)
            )
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(model.phase == .stale)
        .accessibilityLabel(Text("Vote for \(idea.title)", bundle: .module))
        .accessibilityValue(Text("\(vote.votes) votes", bundle: .module))
        .accessibilityAddTraits(vote.voted ? .isSelected : [])
        .accessibilityIdentifier("distilar.vote")
    }
}

extension View {
    /// Draws text and symbols in white over the app's tint, or in black when
    /// the tint is too light for white; in the primary colour otherwise.
    ///
    /// SwiftUI does not say what the tint is, so the content is drawn in it
    /// and filtered: made grey, then pushed to the far end of the scale. The
    /// limit keeps white on the system's blue and red, as its own buttons do,
    /// and gives black on its orange, green and yellow.
    func legible(onTint: Bool) -> some View {
        let limit = 0.55
        return foregroundStyle(onTint ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .grayscale(onTint ? 1 : 0)
            .brightness(onTint ? 0.5 - limit : 0)
            .contrast(onTint ? -100 : 1)
    }
}

/// How far along an idea is; nothing for a stage this version does not know.
private struct StageLabel: View {
    let stage: String

    @ScaledMetric(relativeTo: .caption) private var dot = 7

    var body: some View {
        if let stage = IdeaStage(rawValue: stage) {
            HStack(spacing: 6) {
                Circle()
                    .fill(stage.color)
                    .frame(width: dot, height: dot)
                    .accessibilityHidden(true)
                stage.title
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension View {
    /// Says that a vote went back to what it was.
    fileprivate func voteAlert(_ model: IdeasModel, isActive: Bool = true) -> some View {
        alert(
            Text("Your Vote Was Not Sent", bundle: .module),
            isPresented: Binding(
                get: { isActive && model.voteFailed },
                set: { if !$0 { model.voteFailed = false } }
            )
        ) {
            Button(role: .cancel) {} label: { Text("OK", bundle: .module) }
        } message: {
            Text("Try again in a moment.", bundle: .module)
        }
    }
}

extension IdeaStage {
    fileprivate var title: Text {
        switch self {
        case .underReview: Text("Under Review", bundle: .module)
        case .planned: Text("Planned", bundle: .module)
        case .inProgress: Text("In Progress", bundle: .module)
        case .shipped: Text("Shipped", bundle: .module)
        }
    }

    fileprivate var color: Color {
        switch self {
        case .underReview: .gray
        case .planned: .blue
        case .inProgress: .orange
        case .shipped: .green
        }
    }
}

extension IdeaOrder {
    fileprivate var title: Text {
        switch self {
        case .trending: Text("Trending", bundle: .module)
        case .top: Text("Most Votes", bundle: .module)
        case .newest: Text("Newest", bundle: .module)
        }
    }
}
