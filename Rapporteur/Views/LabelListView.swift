import SwiftUI

/// The labels of a repository. A switch sets if a label shows as a chip on the entry screen.
/// The user can also make and delete labels in the GitHub repository.
struct LabelListView: View {
    let repository: Repository

    @Environment(Store.self) private var store
    @Environment(\.self) private var environment
    @State private var newName = ""
    @State private var newColor = Color.blue
    @State private var labelToDelete: Label?
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                ForEach(store.labels[repository.fullName] ?? []) { label in
                    Toggle(isOn: isShown(label)) {
                        HStack {
                            Circle()
                                .fill(label.fillColor)
                                .frame(width: 12, height: 12)
                            Text(label.name)
                        }
                    }
                    .swipeActions {
                        Button("Delete") { labelToDelete = label }
                            .tint(.red)
                    }
                }
            } footer: {
                Text("A label that is on shows on the entry screen. Swipe a label to delete it from GitHub.")
            }

            Section("New label") {
                TextField("Name", text: $newName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ColorPicker("Colour", selection: $newColor, supportsOpacity: false)
                Button("Add") { Task { await add() } }
                    .disabled(trimmedNewName.isEmpty)
                if let problem {
                    Text(problem).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(repository.fullName)
        .task { await store.refreshLabels(of: repository) }
        .confirmationDialog("Delete “\(labelToDelete?.name ?? "")” from \(repository.fullName)?",
                            isPresented: isAskingToDelete, titleVisibility: .visible, presenting: labelToDelete) { label in
            Button("Delete", role: .destructive) { Task { await delete(label) } }
        } message: { _ in
            Text("GitHub also removes the label from all issues. You cannot undo this.")
        }
    }

    private var trimmedNewName: String {
        newName.trimmingCharacters(in: .whitespaces)
    }

    private var isAskingToDelete: Binding<Bool> {
        Binding { labelToDelete != nil } set: { if !$0 { labelToDelete = nil } }
    }

    private func isShown(_ label: Label) -> Binding<Bool> {
        Binding {
            !(store.hiddenLabels[repository.fullName] ?? []).contains(label.name)
        } set: {
            store.setLabel(label, of: repository, isShown: $0)
        }
    }

    private func add() async {
        await reportingProblems {
            try await store.createLabel(name: trimmedNewName, color: Label.hex(of: newColor.resolve(in: environment)), in: repository)
            newName = ""
        }
    }

    private func delete(_ label: Label) async {
        await reportingProblems { try await store.deleteLabel(label, in: repository) }
    }

    private func reportingProblems(_ change: () async throws -> Void) async {
        do {
            try await change()
            problem = nil
        } catch GitHubError.refused(let message) {
            problem = message
        } catch {
            problem = "GitHub did not answer."
        }
    }
}
