import SwiftUI

@main
struct GeoFlyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("GeoFly", id: "main") {
            ContentView(model: delegate.model)
                .frame(minWidth: 760, minHeight: 600)
                .onAppear { delegate.model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 760)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)  // writing to a helper that just died must not kill the app
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [model] event in
            let typing = event.window?.firstResponder is NSTextView
            let shortcut = !event.modifierFlags.isDisjoint(with: [.command, .control, .option])
            // Key-ups always go through, so a key can never get stuck.
            if event.type == .keyDown, typing || shortcut { return event }
            return model.key(event.keyCode, down: event.type == .keyDown) && !typing ? nil : event
        }
    }

    func applicationDidResignActive(_ notification: Notification) { model.releaseKeys() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
}
