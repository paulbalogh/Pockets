import SwiftUI

@main
struct PocketsApp: App {
    @State private var store = Store()

    init() {
        // `Pockets --report` prints a read-only scan to the terminal and exits.
        if CommandLine.arguments.contains("--report") {
            for p in PocketCatalog.all {
                let r = Scanner.scan(p)
                let size = r.status == .done ? r.total.bytes : "\(r.status)"
                print("\(p.name.padding(toLength: 28, withPad: " ", startingAt: 0)) \(size.padding(toLength: 12, withPad: " ", startingAt: 0)) \(r.items.count) items")
            }
            exit(0)
        }
        // Running from `swift run` has no bundle; make it a regular foreground app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Pockets") {
            ContentView()
                .environment(store)
                .frame(minWidth: 900, minHeight: 560)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    store.scanAll()
                }
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Rescan All") { store.scanAll() }
                    .keyboardShortcut("r")
            }
        }
    }
}
