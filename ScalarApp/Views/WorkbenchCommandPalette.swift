import SwiftUI

/// One command in the Workbench command palette (⌘K).
struct WorkbenchPaletteCommand: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    /// A second, quieter label: the example a syntax entry inserts.
    var detail: String? = nil
    var shortcut: String? = nil
    /// More words that find it: "tab" finds New Sheet.
    var keywords: String = ""
    let action: () -> Void

    func matches(_ query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: { $0 == " " })
        guard !words.isEmpty else { return true }
        let haystack = [title, detail ?? "", keywords].joined(separator: " ").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}

/// The ⌘K palette: type to find any Workbench command or syntax example, ↑ ↓ to choose,
/// ↩ to run, esc to close.
struct WorkbenchCommandPalette: View {
    let commands: [WorkbenchPaletteCommand]
    let onClose: () -> Void

    @State private var query: String = ""
    @State private var selection: Int = 0
    @FocusState private var isSearchFocused: Bool

    private static let rowHeight: CGFloat = 34
    private static let maxListHeight: CGFloat = 340

    private var filteredCommands: [WorkbenchPaletteCommand] {
        commands.filter { $0.matches(query) }
    }

    var body: some View {
        let results = filteredCommands

        VStack(spacing: 0) {
            HStack(spacing: ScalarSpace.m) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ScalarBrand.inkTertiary)
                TextField("Search commands and examples", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(ScalarBrand.ink)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if results.indices.contains(selection) {
                            run(results[selection])
                        }
                    }
                    .onKeyPress(.upArrow) {
                        moveSelection(by: -1, count: results.count)
                        return .handled
                    }
                    .onKeyPress(.downArrow) {
                        moveSelection(by: 1, count: results.count)
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        onClose()
                        return .handled
                    }
                    .accessibilityLabel("Search commands")
            }
            .padding(.horizontal, ScalarSpace.l)
            .frame(height: 48)

            HairlineDivider()

            if results.isEmpty {
                Text("No command matches “\(query)”.")
                    .font(ScalarFont.caption)
                    .foregroundStyle(ScalarBrand.inkTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, ScalarSpace.xl)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, command in
                                row(command, index: index, isSelected: index == selection)
                                    .id(command.id)
                            }
                        }
                        .padding(ScalarSpace.s)
                    }
                    .frame(height: min(CGFloat(results.count) * Self.rowHeight + ScalarSpace.s * 2, Self.maxListHeight))
                    .onChange(of: selection) { _, newValue in
                        guard results.indices.contains(newValue) else { return }
                        proxy.scrollTo(results[newValue].id)
                    }
                }
            }

            HairlineDivider()

            HStack(spacing: ScalarSpace.l) {
                Text("↑↓ Choose")
                Text("↩ Run")
                Text("esc Close")
                Spacer()
            }
            .font(ScalarFont.meta)
            .foregroundStyle(ScalarBrand.inkTertiary)
            .padding(.horizontal, ScalarSpace.l)
            .frame(height: ScalarMetrics.statusBarHeight)
        }
        .frame(width: 520)
        .scalarGlass(in: RoundedRectangle(cornerRadius: ScalarRadius.pane, style: .continuous))
        .shadow(color: Color.black.opacity(0.22), radius: 28, x: 0, y: 14)
        .onChange(of: query) { _, _ in
            selection = 0
        }
        .onAppear {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    private func row(_ command: WorkbenchPaletteCommand, index: Int, isSelected: Bool) -> some View {
        Button {
            run(command)
        } label: {
            HStack(spacing: ScalarSpace.m) {
                Image(systemName: command.systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? ScalarBrand.accentText : ScalarBrand.inkSecondary)
                    .frame(width: 18)
                Text(command.title)
                    .font(.system(size: 13))
                    .foregroundStyle(ScalarBrand.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let detail = command.detail {
                    Text(detail)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(ScalarBrand.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: ScalarSpace.s)
                if let shortcut = command.shortcut {
                    Text(shortcut)
                        .font(ScalarFont.meta)
                        .foregroundStyle(ScalarBrand.inkTertiary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, ScalarSpace.m)
            .frame(height: Self.rowHeight)
            .background {
                if isSelected {
                    ScalarAccentWash(shape: RoundedRectangle(cornerRadius: ScalarRadius.row, style: .continuous))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                selection = index
            }
        }
        .accessibilityLabel(command.shortcut.map { "\(command.title), \($0)" } ?? command.title)
    }

    private func moveSelection(by delta: Int, count: Int) {
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    private func run(_ command: WorkbenchPaletteCommand) {
        onClose()
        // After the palette has gone, so the command's focus changes land on the sheet.
        DispatchQueue.main.async {
            command.action()
        }
    }
}
