import AppKit
import SwiftUI

public struct USBMakerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    public init() { Theme.registerFonts() }

    public var body: some Scene {
        Window("BMC+ USB Maker", id: "main") {
            // The title bar takes the top 28 points; the picture runs under it.
            Color.clear.frame(width: RootView.size.width, height: RootView.size.height - 28)
                .overlay(alignment: .bottom) { RootView(model: delegate.model) }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isWorking else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Stop making the stick?"
        alert.informativeText = "If writing has started, the stick won't start BMC+ OS until you write it again."
        alert.addButton(withTitle: "Keep going")
        alert.addButton(withTitle: "Stop and quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        model.stop()
        return .terminateNow
    }
}
