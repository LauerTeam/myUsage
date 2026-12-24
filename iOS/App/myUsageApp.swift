import SwiftUI

@main
struct MyUsageApp: App {
    @StateObject private var store = UsageStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .task { await store.refresh() }
        }
    }
}
