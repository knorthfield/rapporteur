import Network
import SwiftUI

/// The entry screen: type an issue, send it, and the screen clears for the next one.
struct ComposeView: View {
    private enum Field { case title, description }

    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var title = ""
    @State private var description = ""
    @State private var selectedLabels: Set<String> = []
    @State private var sentCount = 0
    @State private var isClearing = false
    @State private var showsSettings = false
    @State private var edgeWhereNextRepositoryEnters: Edge = .trailing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Group {
                TextField("Title", text: $title)
                    .font(.title3.bold())
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { focus = .description }
                TextField("Add a description", text: $description, axis: .vertical)
                    .focused($focus, equals: .description)
            }
            .offset(y: isClearing ? -60 : 0)
            .opacity(isClearing ? 0 : 1)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                if let repository = store.currentRepository, repository.canPush {
                    LabelChips(labels: store.visibleLabels(of: repository), selection: $selectedLabels)
                }
                Spacer(minLength: 0)
                Button("Send", systemImage: "arrow.up", action: send)
                    .labelStyle(.iconOnly)
                    .fontWeight(.bold)
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.extraLarge)
                    .disabled(!canSend)
            }
        }
        .padding()
        .background(Color(.systemGroupedBackground))
        .contentShape(Rectangle())
        .simultaneousGesture(repositorySwipe)
        .sensoryFeedback(.success, trigger: sentCount)
        .onAppear { focus = .title }
        .onChange(of: visibleLabelNames) {
            selectedLabels.formIntersection(visibleLabelNames)
        }
        .sheet(isPresented: $showsSettings, onDismiss: { focus = .title }) {
            SettingsView(edit: edit)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await store.sendOutbox() } }
        }
        .task {
            for await path in NWPathMonitor() where path.status == .satisfied {
                await store.sendOutbox()
            }
        }
    }

    private var header: some View {
        HStack {
            if let current = store.currentRepository {
                Menu {
                    ForEach(store.favourites) { repository in
                        Button(repository.fullName) { store.select(repository) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(current.fullName)
                            .font(.headline)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                    }
                }
                .id(current.fullName)
                .transition(repositoryTransition)
            } else {
                Button("Add a repository") { showsSettings = true }
                    .font(.headline)
            }
            if let issue = store.lastCreatedIssue {
                Link("#\(issue.number) created", destination: issue.htmlUrl)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !store.outbox.isEmpty {
                Text(store.outbox.count, format: .number)
                    .font(.footnote.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .capsule)
                    .accessibilityLabel("\(store.outbox.count) in the outbox")
            }
            Button("Settings", systemImage: "gearshape") { showsSettings = true }
                .labelStyle(.iconOnly)
        }
    }

    private var repositorySwipe: some Gesture {
        DragGesture(minimumDistance: 40).onEnded { drag in
            let distance = drag.translation
            guard abs(distance.width) > abs(distance.height) * 2 else { return }
            let step = distance.width < 0 ? 1 : -1
            edgeWhereNextRepositoryEnters = step > 0 ? .trailing : .leading
            withAnimation(.smooth(duration: 0.25)) { store.selectNeighbour(step) }
        }
    }

    /// The repository name slides in the direction of the swipe.
    private var repositoryTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let entry = edgeWhereNextRepositoryEnters
        let exit: Edge = entry == .trailing ? .leading : .trailing
        return .asymmetric(insertion: .move(edge: entry).combined(with: .opacity),
                           removal: .move(edge: exit).combined(with: .opacity))
    }

    private var visibleLabelNames: [String] {
        store.currentRepository.map { store.visibleLabels(of: $0).map(\.name) } ?? []
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSend: Bool {
        store.currentRepository != nil && !trimmedTitle.isEmpty
    }

    private func edit(_ issue: PendingIssue) {
        if let repository = store.favourites.first(where: { $0.fullName == issue.repositoryFullName }) {
            store.select(repository)
        }
        title = issue.title
        description = issue.body
        selectedLabels = Set(issue.labels)
        store.removeFromOutbox(issue)
        showsSettings = false
    }

    private func send() {
        guard canSend, let repository = store.currentRepository else { return }
        let issue = PendingIssue(repositoryFullName: repository.fullName,
                                 title: trimmedTitle,
                                 body: description.trimmingCharacters(in: .whitespacesAndNewlines),
                                 labels: selectedLabels.sorted())
        sentCount += 1
        focus = .title
        withAnimation(.easeIn(duration: 0.2)) {
            isClearing = true
        } completion: {
            title = ""
            description = ""
            selectedLabels = []
            isClearing = false
        }
        Task { await store.send(issue) }
    }
}
