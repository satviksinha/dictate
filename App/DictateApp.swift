import SwiftUI

@main
struct DictateApp: App {
    var body: some Scene {
        WindowGroup {
            RootView(model: AppModel.shared)
        }
    }
}
