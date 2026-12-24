import SwiftUI

@main
struct DouyinHelperApp: App {
    @State private var showBrowser = false
    @State private var rawText = ""

    var body: some Scene {
        WindowGroup {
            HomeView { text in
                rawText = text
                showBrowser = true
            }
            .fullScreenCover(isPresented: $showBrowser) {
                BrowserView(rawText: rawText)
                    .ignoresSafeArea()
            }
        }
    }
}
