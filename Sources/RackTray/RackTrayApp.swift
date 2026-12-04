import AppKit
import SwiftUI

final class RackTrayAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the app strictly in the macOS menu bar with no Dock icon
        NSApplication.shared.setActivationPolicy(.accessory)
    }
}

@main
struct RackTrayApp: App {
    @NSApplicationDelegateAdaptor(RackTrayAppDelegate.self) private var appDelegate
    private let viewModel = HUDViewModel()

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(viewModel: viewModel)
                .onAppear {
                    viewModel.startMonitoring()
                }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: viewModel.menuBarSymbolName)
                if let badge = viewModel.menuBarBadgeText {
                    Text(badge)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
