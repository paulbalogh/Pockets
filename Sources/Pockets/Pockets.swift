import Foundation

// MARK: - Pocket definitions

enum PocketCategory: String, CaseIterable, Identifiable {
    case developer = "Developer"
    case system = "System & Apps"
    case personal = "Personal Files"
    var id: String { rawValue }
}

/// How risky it is to remove the contents of a pocket.
enum Safety {
    case safe      // regenerated automatically
    case review    // fine to remove, but glance first
    case caution   // personal data – think twice

    var label: String {
        switch self {
        case .safe: "Safe"
        case .review: "Review"
        case .caution: "Caution"
        }
    }
}

/// What the per-item buttons do for a pocket.
enum ItemAction {
    case moveToTrash
    case deletePermanently   // used only for the Trash itself
    case none                // only a command can clean this pocket
}

/// A shell command offered as a one-click clean-up for a pocket.
struct CommandAction: Identifiable {
    let title: String
    let command: String
    let explanation: String
    var id: String { command }
}

/// How a pocket finds its items.
enum ScanRule {
    /// Every direct child of each directory becomes an item.
    case children(of: [String], excluding: Set<String> = [])
    /// Each existing path (file or folder) becomes one item.
    case paths([String])
    /// Files directly in a folder that match a predicate.
    case files(in: String, match: @Sendable (URL, Date?) -> Bool)
    /// Walk project roots looking for build/dependency folders.
    case projectArtifacts(roots: [String])
    /// Walk the home folder for very large files.
    case largeFiles(minBytes: Int64, skipping: [String])
}

struct Pocket: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let category: PocketCategory
    let safety: Safety
    let summary: String
    let rule: ScanRule
    var itemAction: ItemAction = .moveToTrash
    var commands: [CommandAction] = []
}

private let home = FileManager.default.homeDirectoryForCurrentUser.path
func h(_ p: String) -> String { (home as NSString).appendingPathComponent(p) }

enum PocketCatalog {
    static let devCacheNames: Set<String> = ["Homebrew", "pnpm", "Yarn", "pip", "CocoaPods", "ms-playwright", "go-build", "JetBrains"]

    static let all: [Pocket] = [
        // Developer
        Pocket(id: "derived-data", name: "Xcode DerivedData", symbol: "hammer",
               category: .developer, safety: .safe,
               summary: "Intermediate build products and indexes. Xcode rebuilds them the next time you build a project.",
               rule: .children(of: [h("Library/Developer/Xcode/DerivedData")])),
        Pocket(id: "xcode-archives", name: "Xcode Archives", symbol: "archivebox",
               category: .developer, safety: .review,
               summary: "Archived app builds. Keep any you may need for crash symbolication of shipped versions.",
               rule: .children(of: [h("Library/Developer/Xcode/Archives")])),
        Pocket(id: "device-support", name: "Device Support Files", symbol: "iphone",
               category: .developer, safety: .safe,
               summary: "Debug symbols copied from connected devices, one folder per OS version. Re-downloaded when you connect a device again.",
               rule: .children(of: [h("Library/Developer/Xcode/iOS DeviceSupport"),
                                    h("Library/Developer/Xcode/watchOS DeviceSupport"),
                                    h("Library/Developer/Xcode/tvOS DeviceSupport"),
                                    h("Library/Developer/Xcode/visionOS DeviceSupport")])),
        Pocket(id: "simulators", name: "Simulator Devices", symbol: "ipad.and.iphone",
               category: .developer, safety: .review,
               summary: "Simulator devices and their app data. The command below removes only simulators for runtimes that are no longer installed.",
               rule: .children(of: [h("Library/Developer/CoreSimulator/Devices")], excluding: ["device_set.plist"]),
               itemAction: .none,
               commands: [CommandAction(title: "Delete Unavailable Simulators",
                                        command: "xcrun simctl delete unavailable",
                                        explanation: "Removes simulators whose runtime is no longer installed.")]),
        Pocket(id: "project-artifacts", name: "Project Build Folders", symbol: "shippingbox",
               category: .developer, safety: .review,
               summary: "node_modules, .next, .turbo, Rust target/ and Python virtualenvs inside your project folders. Reinstall with your package manager when you return to a project.",
               rule: .projectArtifacts(roots: ["Developer", "Projects", "projects", "Code", "code", "src", "repos", "dev", "work", "GitHub", "Documents", "Desktop"].map(h))),
        Pocket(id: "package-caches", name: "Package Manager Caches", symbol: "tray.2",
               category: .developer, safety: .safe,
               summary: "Download caches for Homebrew, npm, pnpm, Yarn, Bun, pip, CocoaPods, Gradle, Cargo and others. Packages are re-downloaded on demand.",
               rule: .paths([h(".npm/_cacache"), h("Library/pnpm/store"), h("Library/Caches/pnpm"),
                             h("Library/Caches/Yarn"), h(".yarn/berry/cache"), h(".bun/install/cache"),
                             h("Library/Caches/Homebrew"), h("Library/Caches/pip"), h("Library/Caches/CocoaPods"),
                             h(".gradle/caches"), h(".cargo/registry/cache"), h("Library/Caches/ms-playwright"),
                             h("Library/Caches/go-build"), h(".cache/huggingface")]),
               commands: [CommandAction(title: "brew cleanup", command: "brew cleanup --prune=all",
                                        explanation: "Removes old Homebrew downloads and outdated versions of installed formulae."),
                          CommandAction(title: "npm cache clean", command: "npm cache clean --force",
                                        explanation: "Empties the npm download cache.")]),
        Pocket(id: "docker", name: "Docker Disk Image", symbol: "cube.box",
               category: .developer, safety: .review,
               summary: "Docker Desktop keeps images, containers and volumes in one disk image. Prune from Docker rather than deleting the file.",
               rule: .paths([h("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw")]),
               itemAction: .none,
               commands: [CommandAction(title: "Prune Unused Docker Data", command: "docker system prune -f",
                                        explanation: "Removes stopped containers, unused networks, dangling images and build cache. Docker must be running.")]),

        // System & apps
        Pocket(id: "caches", name: "App Caches", symbol: "internaldrive",
               category: .system, safety: .safe,
               summary: "Caches apps keep in ~/Library/Caches. Apps rebuild them, though they may start up slower once. Quit an app before removing its cache.",
               rule: .children(of: [h("Library/Caches")], excluding: devCacheNames)),
        Pocket(id: "logs", name: "Logs", symbol: "doc.text",
               category: .system, safety: .safe,
               summary: "Diagnostic logs written by apps. Only needed when troubleshooting.",
               rule: .children(of: [h("Library/Logs")])),
        Pocket(id: "ios-backups", name: "iPhone & iPad Backups", symbol: "externaldrive.badge.timemachine",
               category: .system, safety: .caution,
               summary: "Local device backups made by Finder. Remove only those you no longer need. Requires Full Disk Access to read.",
               rule: .children(of: [h("Library/Application Support/MobileSync/Backup")])),
        Pocket(id: "mail-downloads", name: "Mail Attachments", symbol: "paperclip",
               category: .system, safety: .review,
               summary: "Attachments Mail saved when you opened them. The originals stay in your mailbox.",
               rule: .children(of: [h("Library/Containers/com.apple.mail/Data/Library/Mail Downloads")])),
        Pocket(id: "trash", name: "Trash", symbol: "trash",
               category: .system, safety: .caution,
               summary: "Items already in the Trash still take up space until it is emptied. Deleting here cannot be undone.",
               rule: .children(of: [h(".Trash")], excluding: [".DS_Store"]),
               itemAction: .deletePermanently),

        // Personal
        Pocket(id: "installers", name: "Installers in Downloads", symbol: "arrow.down.app",
               category: .personal, safety: .safe,
               summary: "Disk images, packages and archives in Downloads. Usually not needed once the app is installed.",
               rule: .files(in: h("Downloads"), match: { url, _ in
                   ["dmg", "pkg", "xip", "iso", "mpkg"].contains(url.pathExtension.lowercased())
               })),
        Pocket(id: "old-downloads", name: "Old Downloads", symbol: "clock.arrow.circlepath",
               category: .personal, safety: .review,
               summary: "Everything else in Downloads that has not changed in 90 days.",
               rule: .files(in: h("Downloads"), match: { url, date in
                   guard !["dmg", "pkg", "xip", "iso", "mpkg"].contains(url.pathExtension.lowercased()),
                         let date else { return false }
                   return date < Date().addingTimeInterval(-90 * 86_400)
               })),
        Pocket(id: "large-files", name: "Large Files", symbol: "doc.zipper",
               category: .personal, safety: .caution,
               summary: "Single files over 500 MB in your home folder (outside Library and Downloads).",
               rule: .largeFiles(minBytes: 500_000_000, skipping: [h("Library"), h("Downloads"), h(".Trash")])),
    ]
}
