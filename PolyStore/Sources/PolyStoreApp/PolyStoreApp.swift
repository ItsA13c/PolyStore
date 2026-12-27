import SwiftUI

@main
struct PolyStoreApp: App {
    @StateObject private var model = StoreModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(model.colorSchemeOverride ?? .dark)
                .tint(Color.polyAccent)
                .background(Color.polyBG.ignoresSafeArea())
                .task {
                    await model.refreshCatalog()
                }
                .onOpenURL { url in
                    model.log("Opened URL: \(url.scheme ?? "")://\(url.host ?? "")")
                }
        }
    }
}
