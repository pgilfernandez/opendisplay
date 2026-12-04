import AppKit
import Combine
import SwiftUI
import Sparkle

/// MenuBarExtra was introduced in Ventura; Monterey uses an AppKit popover
/// with the same controls and presentation preferences.
@MainActor
final class MontereyStatusItem: NSObject {
    static let shared = MontereyStatusItem()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var observation: AnyCancellable?

    func start(updater: SPUStandardUpdaterController) {
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: ContentView(controller: .shared, updater: updater))
        observation = SenderController.shared.$sessions.sink { [weak self] sessions in
            self?.item?.button?.image = NSImage(systemSymbolName: sessions.isEmpty
                ? "rectangle.on.rectangle" : "rectangle.on.rectangle.fill",
                accessibilityDescription: "OpenDisplay")
        }
        update()
    }

    func update() {
        guard SenderController.shared.presentation == .menuBar else {
            popover.close()
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: SenderController.shared.running
            ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle",
            accessibilityDescription: "OpenDisplay")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        self.item = item
    }

    @objc private func toggle() {
        guard let button = item?.button else { return }
        if popover.isShown { popover.close() }
        else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

extension View {
    @ViewBuilder func compatibleGroupedForm() -> some View {
        if #available(macOS 13, *) { self.formStyle(.grouped) }
        else { ScrollView { self.padding() } }
    }
}
