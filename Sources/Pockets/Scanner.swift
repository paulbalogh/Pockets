import Foundation

struct PocketItem: Identifiable, Hashable, Sendable {
    let url: URL
    let size: Int64
    let modified: Date?
    var detail: String? = nil

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var modifiedSort: Date { modified ?? .distantPast }
}

enum ScanStatus: Equatable {
    case pending, scanning, done, notFound, accessDenied
}

struct ScanResult {
    var status: ScanStatus = .pending
    var items: [PocketItem] = []
    var total: Int64 { items.reduce(0) { $0 + $1.size } }
}

enum Scanner {
    private static let fm = FileManager.default
    private static let sizeKeys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isDirectoryKey]

    // MARK: Sizes

    /// On-disk (allocated) size of a file or folder, recursively.
    static func allocatedSize(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: Set(sizeKeys + [.isSymbolicLinkKey]))
        if values?.isSymbolicLink == true { return 0 }
        guard values?.isDirectory == true else {
            return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        var total: Int64 = 0
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: sizeKeys, options: [],
                                    errorHandler: { _, _ in true }) else { return 0 }
        for case let child as URL in e {
            guard let v = try? child.resourceValues(forKeys: Set(sizeKeys)), v.isDirectory != true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private static func item(_ url: URL, detail: String? = nil) -> PocketItem {
        PocketItem(url: url, size: allocatedSize(of: url), modified: modified(url), detail: detail)
    }

    /// "iPhone 16 Pro — iOS 18.2" for a CoreSimulator device folder, nil otherwise.
    private static func simulatorLabel(_ url: URL) -> String? {
        guard let d = NSDictionary(contentsOf: url.appendingPathComponent("device.plist")),
              let name = d["name"] as? String else { return nil }
        let runtime = (d["runtime"] as? String)?
            .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.", with: "")
            .replacingOccurrences(of: "-", with: " ")
        return runtime.map { "\(name) — \($0)" } ?? name
    }

    /// Sizes many folders at once across all CPU cores.
    private static func items(_ entries: [(URL, String?)]) -> [PocketItem] {
        var out = [PocketItem?](repeating: nil, count: entries.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: entries.count) { i in
            let it = item(entries[i].0, detail: entries[i].1)
            lock.lock(); out[i] = it; lock.unlock()
        }
        return out.compactMap { $0 }
    }

    // MARK: Scanning

    static func scan(_ pocket: Pocket) -> ScanResult {
        var result = ScanResult(status: .done)
        switch pocket.rule {
        case let .children(dirs, excluding):
            var sawAny = false
            for dir in dirs {
                let url = URL(fileURLWithPath: dir)
                guard fm.fileExists(atPath: dir) else { continue }
                sawAny = true
                do {
                    let kids = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
                    result.items += items(kids.filter { !excluding.contains($0.lastPathComponent) }.map { ($0, simulatorLabel($0)) })
                } catch {
                    return ScanResult(status: .accessDenied)
                }
            }
            if !sawAny { result.status = .notFound }

        case let .paths(paths):
            result.items = items(paths.filter { fm.fileExists(atPath: $0) }.map {
                let url = URL(fileURLWithPath: $0)
                return (url, "…/" + url.pathComponents.suffix(3).joined(separator: "/"))
            })
            if result.items.isEmpty { result.status = .notFound }

        case let .files(dir, match):
            let url = URL(fileURLWithPath: dir)
            guard let kids = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey],
                                                         options: [.skipsHiddenFiles]) else {
                return ScanResult(status: fm.fileExists(atPath: dir) ? .accessDenied : .notFound)
            }
            result.items = items(kids.filter { match($0, modified($0)) }.map { ($0, nil) })

        case let .projectArtifacts(roots):
            result.items = findProjectArtifacts(roots: roots)

        case let .largeFiles(minBytes, skipping):
            result.items = findLargeFiles(minBytes: minBytes, skipping: Set(skipping))
        }
        result.items.removeAll { $0.size == 0 && pocket.id != "simulators" }
        result.items.sort { $0.size > $1.size }
        return result
    }

    /// Folders inside projects that can be regenerated.
    private static func artifactKind(_ url: URL) -> String? {
        let name = url.lastPathComponent
        let parent = url.deletingLastPathComponent()
        switch name {
        case "node_modules": return "npm dependencies"
        case ".next": return "Next.js build"
        case ".turbo": return "Turborepo cache"
        case ".nuxt", ".svelte-kit", ".parcel-cache", ".expo": return "framework build cache"
        case "target" where fm.fileExists(atPath: parent.appendingPathComponent("Cargo.toml").path): return "Rust build"
        case _ where (name == ".venv" || name == "venv") && fm.fileExists(atPath: url.appendingPathComponent("pyvenv.cfg").path): return "Python virtualenv"
        case "Pods" where fm.fileExists(atPath: parent.appendingPathComponent("Podfile").path): return "CocoaPods"
        default: return nil
        }
    }

    private static func findProjectArtifacts(roots: [String]) -> [PocketItem] {
        var found: [(URL, String?)] = []
        var seen = Set<String>()
        for root in roots {
            let rootURL = URL(fileURLWithPath: root).resolvingSymlinksInPath()
            guard !seen.contains(rootURL.path),
                  let e = fm.enumerator(at: rootURL, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                                        options: [], errorHandler: { _, _ in true }) else { continue }
            seen.insert(rootURL.path)
            for case let url as URL in e {
                guard let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), v.isDirectory == true else { continue }
                let name = url.lastPathComponent
                if e.level > 7 || name == ".git" || name == "Library" || v.isPackage == true {
                    e.skipDescendants(); continue
                }
                if let kind = artifactKind(url) {
                    e.skipDescendants()
                    guard !seen.contains(url.path) else { continue }
                    seen.insert(url.path)
                    let project = url.deletingLastPathComponent().lastPathComponent
                    found.append((url, "\(project) — \(kind)"))
                }
            }
        }
        return items(found)
    }

    private static func findLargeFiles(minBytes: Int64, skipping: Set<String>) -> [PocketItem] {
        let root = fm.homeDirectoryForCurrentUser
        let keys: [URLResourceKey] = [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey]
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                    options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                    errorHandler: { _, _ in true }) else { return [] }
        var found: [PocketItem] = []
        for case let url as URL in e {
            if skipping.contains(url.path) || url.lastPathComponent == "node_modules" { e.skipDescendants(); continue }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isDirectory != true else { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            if size >= minBytes {
                let folder = url.deletingLastPathComponent().path.replacingOccurrences(of: root.path, with: "~")
                found.append(PocketItem(url: url, size: size, modified: v.contentModificationDate, detail: folder))
            }
        }
        return found
    }

    // MARK: Disk

    static func diskSpace() -> (free: Int64, total: Int64) {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        return (v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeTotalCapacity ?? 0))
    }
}

extension Int64 {
    var bytes: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
