import SwiftUI

@main
struct MicshareApp: App {
    @StateObject private var session = SessionController()
    @StateObject private var keepAwake = KeepAwake()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .environmentObject(keepAwake)
        }
    }
}
