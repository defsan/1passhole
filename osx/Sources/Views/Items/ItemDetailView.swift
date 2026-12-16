import SwiftUI

struct ItemDetailView: View {
    let item: Item
    var onEdit: () -> Void

    @Environment(AppState.self) private var appState
    @State private var payload: ItemPayload?
    @State private var revealedFields: Set<UUID> = []
    @State private var errorMessage: String?
    @State private var showMetadata = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack(spacing: 14) {
                    Image(systemName: item.type.iconName)
                        .font(.largeTitle)
                        .foregroundStyle(.tint)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.title2.weight(.semibold))
                        Text(item.type.displayName)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        onEdit()
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .buttonStyle(.bordered)
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }

                if let payload {
                    GroupedDetailFields(fields: payload.fields, revealedFields: $revealedFields)

                    if let notes = payload.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("notes")
                                .font(.subheadline)
                                .foregroundStyle(.tint)
                            Text(notes)
                                .font(.body)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 4)
                    }
                }

                Spacer()

                // Collapsible metadata
                DisclosureGroup(isExpanded: $showMetadata) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Created \(item.createdAt.formatted(date: .complete, time: .shortened))")
                        Text("Modified \(item.modifiedAt.formatted(date: .complete, time: .shortened))")
                    }
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
                } label: {
                    Text("Last edited \(item.modifiedAt.formatted(date: .complete, time: .standard))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .onAppear { decrypt() }
        .onChange(of: item) { decrypt() }
    }

    private func decrypt() {
        revealedFields = []
        let service = VaultService(
            modelContext: appState.modelContainer.mainContext,
            crypto: appState.cryptoEngine
        )
        do {
            payload = try service.decryptItem(item)
            errorMessage = nil
        } catch {
            payload = nil
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Field row styled like 1Password

struct DetailFieldRow: View {
    let field: ItemField
    let isRevealed: Bool
    let onToggleReveal: () -> Void
    let onCopy: () -> Void

    var body: some View {
        CopyableFieldRow(label: field.displayLabel, onCopy: onCopy) {
            Text(verbatim: field.isConcealed && !isRevealed ? String(repeating: "●", count: 10) : field.value)
                .font(.body)
        } controls: {
            if field.isConcealed {
                Button(action: onToggleReveal) {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                }
                .help(isRevealed ? "Hide value" : "Reveal value")
            } else if field.type == .url, let url = URL(string: field.value),
                      let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme) {
                Link(destination: url) {
                    Image(systemName: "arrow.up.right.square")
                }
                .help("Open website")
            }
        }
    }
}

/// The background button covers the padding and empty space. Foreground controls
/// are siblings, so revealing a password or opening a URL never triggers copy.
struct CopyableFieldRow<Value: View, Controls: View>: View {
    let label: String
    let onCopy: () -> Void
    @ViewBuilder let value: () -> Value
    @ViewBuilder let controls: () -> Controls

    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label.lowercased())
                    .font(.subheadline)
                    .foregroundStyle(.tint)
                value()
                    .textSelection(.disabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: copy)

            HStack(spacing: 10) {
                controls()
                Button(action: copy) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .frame(width: 26, height: 28)
                }
                .accessibilityLabel("Copy \(label)")
                .help(copied ? "Copied" : "Copy \(label)")
            }
            .font(.system(size: 21))
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background {
            Button(action: copy) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(hovering ? 0.13 : 0))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            .focusable(false)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { copied = false }
        }
    }

    private func copy() {
        onCopy()
        copied = true
    }
}

// MARK: - Card style GroupBox

struct CardGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.content
            .padding(.horizontal, 12)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.background)
                    .stroke(.separator, lineWidth: 1)
            }
    }
}
