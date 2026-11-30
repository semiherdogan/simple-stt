import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let environment = AppEnvironment()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Event monitors and permission prompts need a launched NSApplication, not App.init.
        environment.bootstrap()
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment.endOutputVolumeDuck()
    }
}
