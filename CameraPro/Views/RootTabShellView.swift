import SwiftUI
import CPDesignSystem

struct RootTabShellView: View {
    @EnvironmentObject private var vm: CameraProViewModel

    var body: some View {
        ZStack(alignment: .bottom) {
            vm.theme.canvasBackground
                .ignoresSafeArea()

            Group {
                switch vm.selectedTab {
                case 0:
                    CameraView()
                case 1:
                    EditorStudioView()
                case 2:
                    BatchProcessingView()
                case 3:
                    LibraryAndLUTsView()
                default:
                    ToolsAndSideStoreView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Barra de navegação translúcida compacta (oculta em modo Minimalista durante gravação!)
            if !(vm.selectedTab == 0 && vm.uiMode == .minimalist && vm.isRecording) {
                bottomDockBar
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
        }
        .onAppear {
            vm.startCameraPreview()
        }
    }

    private var bottomDockBar: some View {
        HStack(spacing: 4) {
            dockItem(tab: 0, title: "Câmera", icon: "camera.aperture")
            dockItem(tab: 1, title: "Editor", icon: "slider.horizontal.below.square.and.square.filled")
            dockItem(tab: 2, title: "Lote", icon: "square.stack.3d.up")
            dockItem(tab: 3, title: "LUTs", icon: "film.stack")
            dockItem(tab: 4, title: "Pro & Side", icon: "gearshape.2")
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .cpAdaptiveGlass(.capsule, prominent: false, interactive: true)
    }

    private func dockItem(tab: Int, title: String, icon: String) -> some View {
        let active = vm.selectedTab == tab
        return Button {
            CPHaptics.tick()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                vm.selectedTab = tab
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: active ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? vm.theme.accentColor : Color.white.opacity(0.75))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
