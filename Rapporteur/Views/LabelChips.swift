import SwiftUI

/// The labels of a repository in one glass capsule. A tap selects or deselects a label.
struct LabelChips: View {
    let labels: [Label]
    @Binding var selection: Set<String>

    var body: some View {
        if !labels.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(labels) { label in
                        chip(for: label)
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
            .clipShape(.capsule)
            .glassEffect(.regular, in: .capsule)
            .animation(.smooth, value: selection)
        }
    }

    @ViewBuilder
    private func chip(for label: Label) -> some View {
        let isSelected = selection.contains(label.name)
        Button {
            if isSelected { selection.remove(label.name) } else { selection.insert(label.name) }
        } label: {
            HStack(spacing: 6) {
                if !isSelected {
                    Circle()
                        .fill(label.fillColor)
                        .frame(width: 8, height: 8)
                }
                Text(label.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? AnyShapeStyle(label.needsDarkText ? Color.black : Color.white)
                                        : AnyShapeStyle(.secondary))
            .contentShape(.capsule)
            .glassEffect(isSelected ? .regular.tint(label.fillColor).interactive() : .identity, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
