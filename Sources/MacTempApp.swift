import SwiftUI

@main
struct MacTempApp: App {
    @StateObject private var monitor = TempMonitor()
    @StateObject private var cleaner = DiskCleaner()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(monitor: monitor, cleaner: cleaner)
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
