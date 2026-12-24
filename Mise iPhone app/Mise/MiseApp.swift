import SwiftUI
import UserNotifications

@main
struct MiseApp: App {
    init() { UNUserNotificationCenter.current().delegate = Reminders.shared }

    var body: some Scene {
        WindowGroup {
            WebScreen()
                .ignoresSafeArea()
                .background(Color.black)
                .preferredColorScheme(.dark)
        }
    }
}
