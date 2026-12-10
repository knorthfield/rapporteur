import SwiftUI

/// The labels of a repository. A switch sets if a label shows as a chip on the entry screen.
struct LabelListView: View {
    let repository: Repository

    @Environment(Store.self) private var store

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
                }
            } footer: {
                Text("A label that is on shows on the entry screen.")
            }
        }
        .navigationTitle(repository.fullName)
        .task { await store.refreshLabels(of: repository) }
    }

    private func isShown(_ label: Label) -> Binding<Bool> {
        Binding {
            !(store.hiddenLabels[repository.fullName] ?? []).contains(label.name)
        } set: {
            store.setLabel(label, of: repository, isShown: $0)
        }
    }
}
