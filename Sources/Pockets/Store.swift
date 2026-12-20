import AppKit
import Observation

struct CommandRun: Identifiable {
    let id = UUID()
    let action: CommandAction
    var output = ""
    var finished = false
    var exitCode: Int32 = 0
}

@MainActor
@Observable
final class Store {
    var results: [String: ScanResult] = [:]
    var disk: (free: Int64, total: Int64) = Scanner.diskSpace()
    var freedThisSession: Int64 = 0
    var isScanning = false
    var lastError: String?
    var commandRun: CommandRun?

    /// Checked entries across every pocket, keyed by item path.
    var selected = Set<String>()

    func result(_ pocket: Pocket) -> ScanResult { results[pocket.id] ?? ScanResult() }

    // MARK: Global selection

    func isSelected(_ item: PocketItem) -> Bool { selected.contains(item.id) }

    func setSelected(_ item: PocketItem, _ on: Bool) {
        if on { selected.insert(item.id) } else { selected.remove(item.id) }
    }

    func selectAll(in pocket: Pocket) { selected.formUnion(result(pocket).items.map(\.id)) }
    func selectNone(in pocket: Pocket) { selected.subtract(result(pocket).items.map(\.id)) }

    /// Selected entries grouped by the pocket they were found in.
    var selection: [(pocket: Pocket, items: [PocketItem])] {
        PocketCatalog.all.compactMap { p in
            guard p.itemAction != .none else { return nil }
            let items = result(p).items.filter { selected.contains($0.id) }
            return items.isEmpty ? nil : (p, items)
        }
    }

    func selectedCount(in pocket: Pocket) -> Int { result(pocket).items.filter { selected.contains($0.id) }.count }

    /// Moves every selected entry to the Trash; entries already in the Trash are deleted permanently.
    func removeSelected() {
        for group in selection {
            remove(Set(group.items.map(\.id)), from: group.pocket,
                   permanently: group.pocket.itemAction == .deletePermanently)
        }
    }

    /// Drops selections for entries that no longer exist after a scan.
    private func pruneSelection() {
        let live = Set(results.values.flatMap { $0.items.map(\.id) })
        selected.formIntersection(live)
    }

    var reclaimable: Int64 {
        PocketCatalog.all.reduce(0) { $0 + result($1).total }
    }

    func scanAll() {
        guard !isScanning else { return }
        isScanning = true
        for p in PocketCatalog.all { results[p.id] = ScanResult(status: .scanning) }
        Task {
            await withTaskGroup(of: (String, ScanResult).self) { group in
                for p in PocketCatalog.all {
                    group.addTask { (p.id, await Self.scanOffMain(p)) }
                }
                for await (id, r) in group { results[id] = r }
            }
            disk = Scanner.diskSpace()
            isScanning = false
            pruneSelection()
        }
    }

    func rescan(_ pocket: Pocket) {
        results[pocket.id] = ScanResult(status: .scanning)
        Task {
            results[pocket.id] = await Self.scanOffMain(pocket)
            disk = Scanner.diskSpace()
            if !isScanning { pruneSelection() }
        }
    }

    nonisolated private static func scanOffMain(_ p: Pocket) async -> ScanResult {
        await Task.detached(priority: .userInitiated) { Scanner.scan(p) }.value
    }

    // MARK: Clean-up

    /// Moves items to the Trash (recoverable) or deletes them permanently.
    func remove(_ ids: Set<String>, from pocket: Pocket, permanently: Bool) {
        var r = result(pocket)
        var failures: [String] = []
        for item in r.items where ids.contains(item.id) {
            if !FileManager.default.fileExists(atPath: item.url.path) {
                r.items.removeAll { $0.id == item.id }; selected.remove(item.id); continue
            }
            do {
                if permanently {
                    try FileManager.default.removeItem(at: item.url)
                } else {
                    try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                }
                r.items.removeAll { $0.id == item.id }
                selected.remove(item.id)
                // Moving to Trash does not free space until the Trash is emptied.
                if permanently { freedThisSession += item.size }
            } catch {
                failures.append("\(item.name): \(error.localizedDescription)")
            }
        }
        results[pocket.id] = r
        if !permanently, let trash = PocketCatalog.all.first(where: { $0.id == "trash" }) { rescan(trash) }
        disk = Scanner.diskSpace()
        if !failures.isEmpty { lastError = ([lastError].compactMap { $0 } + failures).joined(separator: "\n") }
    }

    func run(_ action: CommandAction, for pocket: Pocket) {
        commandRun = CommandRun(action: action)
        let before = Scanner.diskSpace().free
        Task {
            let (code, output) = await Task.detached { Self.shell(action.command) }.value
            commandRun?.output = output.isEmpty ? "(no output)" : output
            commandRun?.exitCode = code
            commandRun?.finished = true
            let after = Scanner.diskSpace().free
            if after > before { freedThisSession += after - before }
            rescan(pocket)
        }
    }

    /// Runs a command through a login shell so Homebrew/Docker/npm are on PATH.
    nonisolated private static func shell(_ command: String) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", command]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    // MARK: Finder

    func reveal(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}
