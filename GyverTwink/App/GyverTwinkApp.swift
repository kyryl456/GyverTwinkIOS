import SwiftUI

@main
struct GyverTwinkApp: App {
    @StateObject private var controller = GyverTwinkController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(controller)
                .preferredColorScheme(.dark)
        }
    }
}
