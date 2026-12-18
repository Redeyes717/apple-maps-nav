import SwiftUI

@main
struct ProvaMapKitApp: App {
    @StateObject private var guide = GuideModel()

    var body: some Scene {
        WindowGroup {
            ContentView(guide: guide)
                .preferredColorScheme(guide.night ? .dark : .light)
        }
    }
}
