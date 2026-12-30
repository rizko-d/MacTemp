import SwiftUI

@main
struct MacTempApp: App {
    @StateObject private var monitor = TempMonitor()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(monitor: monitor)
        } label: {
            HStack(spacing: 3) {
                Image(nsImage: monitor.menuBarIconImage)
                Text(monitor.menuBarLabel)
                    .monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
