import SwiftUI

struct ContentView: View {
    @Environment(Store.self) private var store
    @State private var selectedPocket: String? = ProcessInfo.processInfo.environment["POCKETS_SELECT"] ?? "overview"

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $selectedPocket)
                .navigationSplitViewColumnWidth(min: 280, ideal: 310)
        } detail: {
            Group {
                if let id = selectedPocket, let pocket = PocketCatalog.all.first(where: { $0.id == id }) {
                    PocketDetail(pocket: pocket).id(pocket.id)
                } else {
                    Overview(selection: $selectedPocket)
                }
            }
            .navigationSplitViewColumnWidth(min: 560, ideal: 700)
            .safeAreaInset(edge: .bottom, spacing: 0) { SelectionBar() }
        }
        .toolbar {
            ToolbarItem {
                Button { store.scanAll() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                    .disabled(store.isScanning)
                    .help("Rescan all pockets (⌘R)")
            }
        }
        .alert("Some items could not be removed",
               isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("Open Full Disk Access Settings") { store.openFullDiskAccessSettings() }
            Button("OK", role: .cancel) {}
        } message: { Text(store.lastError ?? "") }
        .sheet(item: Binding(get: { store.commandRun }, set: { store.commandRun = $0 })) { _ in
            CommandSheet()
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @Environment(Store.self) private var store
    @Binding var selection: String?

    var body: some View {
        List(selection: $selection) {
                Label("Overview", systemImage: "chart.bar.xaxis").tag("overview")
                ForEach(PocketCategory.allCases) { category in
                    Section(category.rawValue) {
                        ForEach(PocketCatalog.all.filter { $0.category == category }) { pocket in
                            PocketRow(pocket: pocket).tag(pocket.id)
                        }
                    }
                }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) { Divider(); DiskSummary() }.background(.bar)
        }
    }
}

struct DiskSummary: View {
    @Environment(Store.self) private var store

    var body: some View {
        let used = max(store.disk.total - store.disk.free, 0)
        let fraction = store.disk.total > 0 ? Double(used) / Double(store.disk.total) : 0
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.disk.free.bytes).font(.title2.weight(.semibold)).monospacedDigit()
                Text("free of \(store.disk.total.bytes)").foregroundStyle(.secondary)
            }
            ProgressView(value: fraction)
                .tint(fraction > 0.9 ? .red : fraction > 0.75 ? .orange : .accentColor)
            HStack {
                if store.isScanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning…").foregroundStyle(.secondary)
                } else {
                    Text("Found \(store.reclaimable.bytes) in pockets").foregroundStyle(.secondary)
                }
                Spacer()
                if store.freedThisSession > 0 {
                    Text("Freed \(store.freedThisSession.bytes)").foregroundStyle(.green)
                }
            }
            .font(.callout)
        }
        .padding(14)
    }
}

struct PocketRow: View {
    @Environment(Store.self) private var store
    let pocket: Pocket

    var body: some View {
        let r = store.result(pocket)
        HStack(spacing: 8) {
            Image(systemName: pocket.symbol).frame(width: 20).foregroundStyle(.secondary)
            Text(pocket.name).lineLimit(1)
            Spacer()
            let checked = store.selectedCount(in: pocket)
            if checked > 0 {
                Text("\(checked)").font(.caption2.weight(.bold)).monospacedDigit()
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule()).foregroundStyle(.white)
                    .help("\(checked) selected")
            }
            switch r.status {
            case .scanning, .pending: ProgressView().controlSize(.mini)
            case .accessDenied: Image(systemName: "lock.fill").foregroundStyle(.secondary).help("Needs Full Disk Access")
            case .notFound: Text("—").foregroundStyle(.tertiary)
            case .done:
                Text(r.total.bytes).monospacedDigit()
                    .foregroundStyle(r.total > 1_000_000_000 ? .primary : .secondary)
                    .fontWeight(r.total > 1_000_000_000 ? .semibold : .regular)
            }
        }
    }
}

struct SafetyBadge: View {
    let safety: Safety
    var color: Color {
        switch safety { case .safe: .green; case .review: .orange; case .caution: .red }
    }
    var body: some View {
        Text(safety.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Detail

struct PocketDetail: View {
    @Environment(Store.self) private var store
    let pocket: Pocket

    /// Highlighted rows (for Reveal / Space); checkboxes are the clean-up selection.
    @State private var highlight = Set<String>()
    @State private var sortOrder = [KeyPathComparator(\PocketItem.size, order: .reverse)]
    @State private var pendingCommand: CommandAction?

    private var result: ScanResult { store.result(pocket) }
    private var items: [PocketItem] { result.items.sorted(using: sortOrder) }
    private var selectable: Bool { pocket.itemAction != .none }
    private var checkedItems: [PocketItem] { result.items.filter { store.isSelected($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            Divider()
            content
            if !result.items.isEmpty { Divider(); actionBar.padding(.horizontal, 12).padding(.vertical, 8) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle(pocket.name)
        .confirmationDialog(pendingCommand.map { "Run “\($0.title)”?" } ?? "",
                            isPresented: Binding(get: { pendingCommand != nil }, set: { if !$0 { pendingCommand = nil } })) {
            Button("Run", role: .destructive) {
                if let c = pendingCommand { store.run(c, for: pocket) }
                pendingCommand = nil
            }
        } message: {
            if let c = pendingCommand { Text("\(c.explanation)\n\n$ \(c.command)") }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: pocket.symbol)
                .font(.system(size: 28)).foregroundStyle(.tint).frame(width: 40)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(pocket.name).font(.title2.weight(.semibold))
                    SafetyBadge(safety: pocket.safety)
                    Spacer()
                    if result.status == .done {
                        Text(result.total.bytes).font(.title2).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Text(pocket.summary).foregroundStyle(.secondary).lineLimit(4)
                if !pocket.commands.isEmpty {
                    HStack {
                        ForEach(pocket.commands) { c in
                            Button { pendingCommand = c } label: { Label(c.title, systemImage: "terminal") }
                                .help(c.command)
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    private func checkBinding(_ item: PocketItem) -> Binding<Bool> {
        Binding(get: { store.isSelected(item) }, set: { store.setSelected(item, $0) })
    }

    /// Space toggles the checkboxes of the highlighted rows.
    private func toggleHighlighted() {
        let rows = result.items.filter { highlight.contains($0.id) }
        let turnOn = rows.contains { !store.isSelected($0) }
        rows.forEach { store.setSelected($0, turnOn) }
    }

    @ViewBuilder private var content: some View {
        switch result.status {
        case .pending, .scanning:
            ProgressView("Scanning…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .accessDenied:
            ContentUnavailableView {
                Label("Needs Full Disk Access", systemImage: "lock")
            } description: {
                Text("macOS protects this folder. Add Pockets in System Settings › Privacy & Security › Full Disk Access, then rescan.")
            } actions: {
                Button("Open Settings") { store.openFullDiskAccessSettings() }
                Button("Rescan") { store.rescan(pocket) }
            }
        case .notFound:
            ContentUnavailableView("Nothing here", systemImage: "checkmark.circle",
                                   description: Text("This pocket doesn’t exist on your Mac."))
        case .done where result.items.isEmpty:
            ContentUnavailableView("Already clean", systemImage: "sparkles",
                                   description: Text("Nothing to free up in this pocket."))
        case .done:
            table
        }
    }

    private var table: some View {
        Table(items, selection: $highlight, sortOrder: $sortOrder) {
            TableColumn("") { item in
                if selectable {
                    Toggle("Select \(item.name)", isOn: checkBinding(item))
                        .toggleStyle(.checkbox).labelsHidden()
                }
            }
            .width(20)
            TableColumn("Name", value: \.name) { item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1)
                    if let d = item.detail {
                        Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                .help(item.url.path)
            }
            TableColumn("Size", value: \.size) { item in
                Text(item.size.bytes).monospacedDigit()
                    .fontWeight(item.size > 1_000_000_000 ? .semibold : .regular)
            }
            .width(min: 80, ideal: 100, max: 130)
            TableColumn("Modified", value: \.modifiedSort) { item in
                Text(item.modified.map { $0.formatted(.relative(presentation: .named)) } ?? "—")
                    .foregroundStyle(.secondary)
            }
            .width(min: 100, ideal: 130, max: 170)
        }
        .onKeyPress(.space) {
            guard selectable, !highlight.isEmpty else { return .ignored }
            toggleHighlighted(); return .handled
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let rows = result.items.filter { ids.contains($0.id) }
            if selectable {
                Button("Check") { rows.forEach { store.setSelected($0, true) } }
                Button("Uncheck") { rows.forEach { store.setSelected($0, false) } }
                Divider()
            }
            Button("Reveal in Finder") { store.reveal(rows.map(\.url)) }
        } primaryAction: { ids in
            store.reveal(result.items.filter { ids.contains($0.id) }.map(\.url))
        }
    }

    private var actionBar: some View {
        HStack {
            if selectable {
                Button("Check All") { store.selectAll(in: pocket) }
                Button("Uncheck All") { store.selectNone(in: pocket) }.disabled(checkedItems.isEmpty)
                if !checkedItems.isEmpty {
                    Text("\(checkedItems.count) checked here · \(checkedItems.reduce(0) { $0 + $1.size }.bytes)")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            } else {
                Text("Use the command above to clean this pocket.").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Reveal in Finder") {
                let rows = highlight.isEmpty ? checkedItems : result.items.filter { highlight.contains($0.id) }
                store.reveal(rows.map(\.url))
            }
            .disabled(highlight.isEmpty && checkedItems.isEmpty)
        }
        .controlSize(.small)
    }
}

// MARK: - Global selection bar

struct SelectionBar: View {
    @Environment(Store.self) private var store
    @State private var confirm = false

    var body: some View {
        let groups = store.selection
        let count = groups.reduce(0) { $0 + $1.items.count }
        let size = groups.reduce(Int64(0)) { $0 + $1.items.reduce(0) { $0 + $1.size } }
        let permanent = groups.filter { $0.pocket.itemAction == .deletePermanently }.reduce(0) { $0 + $1.items.count }
        if count > 0 {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(count) item\(count == 1 ? "" : "s") selected · \(size.bytes)")
                            .fontWeight(.semibold).monospacedDigit()
                        Text(groups.map { "\($0.pocket.name) (\($0.items.count))" }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    }
                    Spacer()
                    Button("Clear Selection") { store.selected.removeAll() }
                    Button("Move to Trash…", role: .destructive) { confirm = true }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.delete, modifiers: .command)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .background(.bar)
            .confirmationDialog("Remove \(count) item\(count == 1 ? "" : "s") (\(size.bytes))?", isPresented: $confirm) {
                Button("Move to Trash", role: .destructive) { store.removeSelected() }
            } message: {
                Text(groups.map { "• \($0.pocket.name): \($0.items.count) item\($0.items.count == 1 ? "" : "s")" }.joined(separator: "\n")
                     + "\n\nYou can put them back from the Trash. Space is freed when you empty the Trash."
                     + (permanent > 0 ? "\n\n\(permanent) item\(permanent == 1 ? " is" : "s are") already in the Trash and will be deleted permanently. This cannot be undone." : ""))
            }
        }
    }
}

// MARK: - Overview

struct Overview: View {
    @Environment(Store.self) private var store
    @Binding var selection: String?

    private var ranked: [(pocket: Pocket, total: Int64)] {
        var rows: [(pocket: Pocket, total: Int64)] = []
        for p in PocketCatalog.all {
            let r = store.result(p)
            if r.status == .done && r.total > 0 { rows.append((p, r.total)) }
        }
        return rows.sorted { $0.total > $1.total }
    }

    var body: some View {
        let ranked = self.ranked
        let top: Int64 = max(ranked.first?.total ?? 1, 1)
        let heading: String = store.isScanning ? "Scanning your Mac…" : "\(store.reclaimable.bytes) found in \(ranked.count) pockets"
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(heading)
                        .font(.largeTitle.weight(.semibold))
                    Text("Biggest first. Green pockets regenerate automatically; orange and red ones deserve a look before you remove anything.")
                        .foregroundStyle(.secondary)
                }
                ForEach(ranked, id: \.pocket.id) { row in
                    OverviewRow(pocket: row.pocket, total: row.total, top: top) { selection = row.pocket.id }
                }
                if store.isScanning { ProgressView().frame(maxWidth: .infinity) }
            }
            .padding(28)
        }
        .navigationTitle("Overview")
    }
}

struct OverviewRow: View {
    let pocket: Pocket
    let total: Int64
    let top: Int64
    let action: () -> Void

    var body: some View {
        let fraction = Double(total) / Double(top)
        let color = SafetyBadge(safety: pocket.safety).color
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: pocket.symbol).frame(width: 20)
                    Text(pocket.name).fontWeight(.medium)
                    SafetyBadge(safety: pocket.safety)
                    Spacer()
                    Text(total.bytes).monospacedDigit().fontWeight(.semibold)
                }
                GeometryReader { geo in
                    Capsule().fill(color.gradient)
                        .frame(width: max(4, geo.size.width * fraction))
                }
                .frame(height: 8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Command output

struct CommandSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let run = store.commandRun
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(run?.action.title ?? "").font(.headline)
                Spacer()
                if run?.finished == false { ProgressView().controlSize(.small) }
                else if let code = run?.exitCode {
                    Label(code == 0 ? "Done" : "Exited with \(code)",
                          systemImage: code == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(code == 0 ? .green : .orange)
                }
            }
            Text("$ " + (run?.action.command ?? "")).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
            ScrollView {
                Text(run?.finished == true ? run!.output : "Running…")
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(8)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Spacer()
                Button("Close") { store.commandRun = nil; dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(run?.finished == false)
            }
        }
        .padding(20)
        .frame(width: 560, height: 380)
    }
}
