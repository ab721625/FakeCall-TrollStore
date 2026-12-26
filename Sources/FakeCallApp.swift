import SwiftUI

@main
struct FakeCallApp: App {
    @StateObject private var callManager = CallManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(callManager)
                .onOpenURL { url in
                    callManager.handleIncomingURL(url)
                }
        }
    }
}
