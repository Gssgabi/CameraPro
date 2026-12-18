import SwiftUI
import CPDesignSystem

@main
struct CameraProApp: App {
    @StateObject private var viewModel = CameraProViewModel()

    var body: some Scene {
        WindowGroup {
            RootTabShellView()
                .environmentObject(viewModel)
                .preferredColorScheme(.dark)
        }
    }
}
