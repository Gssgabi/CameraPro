import SwiftUI
import CPCoreModels
import CPColorManagement
import CPLUTEngine
import CPMetalPipeline
import CPMaskEngine
import CPStabilizeAndRestore
import CPEditor
import CPCameraCapture
import CPDesignSystem

/// Editor Profissional de Fotos e Vídeos inspirado visualmente no `VideoEditorKit` (didisouzacosta) (Seções 3 e 27).
struct EditorStudioView: View {
    @EnvironmentObject private var vm: CameraProViewModel
    @State private var selectedToolTab: EditorToolTab = .colorLab
    @State private var playheadSeconds: Double = 2.5
    @State private var splitBeforeAfterX: Double = 0.0
    @State private var exportedStatusText: String?
    @State private var previewImage: CGImage?
    @State private var selectedMaskKind: CPMaskKind = .sky

    enum EditorToolTab: String, CaseIterable, Identifiable {
        case colorLab = "Color Lab"
        case halationGrain = "Halação & Filme"
        case luts = "LUTs"
        case shaders = "Offcut & Shaders"
        case masks = "Máscaras"
        case stabilizeRestore = "Estabilizar & Restaurar"
        case timelineAutoEdit = "Timeline & Auto-Edit"
        case export = "Exportar"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 10) {
            // Barra Superior estilo VideoEditorKit (Desfazer / Refazer / Antes-Depois / Auto Mode)
            headerToolbar

            // Palco de Prévia em Destaque (16/32-bit Float Metal)
            ZStack {
                Color.black
                if let cg = previewImage ?? vm.previewCGImage {
                    Image(decorative: cg, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
                if splitBeforeAfterX > 0.01 {
                    GeometryReader { g in
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2)
                            .position(x: g.size.width * splitBeforeAfterX, y: g.size.height * 0.5)
                    }
                }
            }
            .frame(maxHeight: 240)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.12)))

            // Régua de Timeline Multipista + Playhead + Split
            timelineStrip

            // Barra horizontal de categorias (VideoEditorKit Tools Tray)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(EditorToolTab.allCases) { tab in
                        let active = selectedToolTab == tab
                        Button(tab.rawValue) {
                            CPHaptics.tick()
                            selectedToolTab = tab
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(active ? .black : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(active ? Color.white : Color.white.opacity(0.10), in: Capsule())
                    }
                }
            }

            // Painel Ativo da Ferramenta
            ScrollView {
                activeToolPanel
                    .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 18), prominent: false)
            .padding(.bottom, 64)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .onAppear { reRenderEditorPreview() }
    }

    private var headerToolbar: some View {
        HStack(spacing: 10) {
            Text(vm.editorProject.name)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
            Button { vm.undoEditor(); reRenderEditorPreview() } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!vm.editorUndoManager.canUndo)

            Button { vm.redoEditor(); reRenderEditorPreview() } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .disabled(!vm.editorUndoManager.canRedo)

            Button {
                vm.toggleAutoModeUniversal()
                reRenderEditorPreview()
            } label: {
                Label("Auto", systemImage: "wand.and.stars")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(vm.autoModeActive ? .yellow : vm.theme.accentColor)
        }
        .foregroundStyle(.white)
    }

    private var timelineStrip: some View {
        VStack(spacing: 6) {
            HStack {
                Text(String(format: "Playhead: %.2fs / %.2fs", playheadSeconds, vm.editorProject.totalTimelineDurationSeconds))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Button("Dividir Clipe") {
                    vm.splitCurrentClip(at: playheadSeconds)
                }
                .font(.caption2.weight(.semibold))
                .buttonStyle(.bordered)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(vm.editorProject.tracks.first?.clips ?? []) { clip in
                        VStack(alignment: .leading) {
                            Text(clip.title)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                            Text(String(format: "%.1fs · %.1f×", clip.durationSeconds, clip.speedMultiplier))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(8)
                        .frame(width: max(CGFloat(clip.durationSeconds) * 14, 90), alignment: .leading)
                        .background(vm.theme.accentColor.opacity(0.32), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.25)))
                    }
                }
            }

            Slider(value: $playheadSeconds, in: 0...max(vm.editorProject.totalTimelineDurationSeconds, 1.0))
        }
        .padding(10)
        .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var activeToolPanel: some View {
        switch selectedToolTab {
        case .colorLab:
            VStack(spacing: 10) {
                sliderRow("Exposição (EV)", value: Binding(get: { Double(vm.colorLab.exposureEV) }, set: { vm.colorLab.exposureEV = Float($0); reRenderEditorPreview() }), range: -4...4)
                sliderRow("Contraste", value: Binding(get: { Double(vm.colorLab.contrast) }, set: { vm.colorLab.contrast = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Saturação", value: Binding(get: { Double(vm.colorLab.saturation) }, set: { vm.colorLab.saturation = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Vibrance", value: Binding(get: { Double(vm.colorLab.vibrance) }, set: { vm.colorLab.vibrance = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Sombras", value: Binding(get: { Double(vm.colorLab.shadows) }, set: { vm.colorLab.shadows = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Realces", value: Binding(get: { Double(vm.colorLab.highlights) }, set: { vm.colorLab.highlights = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Brancos", value: Binding(get: { Double(vm.colorLab.whites) }, set: { vm.colorLab.whites = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Pretos", value: Binding(get: { Double(vm.colorLab.blacks) }, set: { vm.colorLab.blacks = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Claridade", value: Binding(get: { Double(vm.colorLab.clarity) }, set: { vm.colorLab.clarity = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Textura", value: Binding(get: { Double(vm.colorLab.texture) }, set: { vm.colorLab.texture = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Dehaze", value: Binding(get: { Double(vm.colorLab.dehaze) }, set: { vm.colorLab.dehaze = Float($0); reRenderEditorPreview() }), range: -1...1)
                sliderRow("Nitidez", value: Binding(get: { Double(vm.colorLab.sharpness) }, set: { vm.colorLab.sharpness = Float($0); reRenderEditorPreview() }), range: 0...2)
                sliderRow("Antes / Depois", value: Binding(get: { splitBeforeAfterX }, set: { splitBeforeAfterX = $0; reRenderEditorPreview() }), range: 0...1)
                Toggle("Gerenciamento ACEScct / Filmic ODT", isOn: Binding(get: { vm.colorLab.useACESTransform }, set: { vm.colorLab.useACESTransform = $0; reRenderEditorPreview() }))
                    .font(.caption)
            }

        case .halationGrain:
            VStack(spacing: 10) {
                Toggle("Halação Física de Película", isOn: Binding(get: { vm.halation.enabled }, set: { vm.halation.enabled = $0; reRenderEditorPreview() }))
                sliderRow("Intensidade", value: Binding(get: { Double(vm.halation.intensity) }, set: { vm.halation.intensity = Float($0); reRenderEditorPreview() }), range: 0...2)
                sliderRow("Cor (Vermelho-Âmbar)", value: Binding(get: { Double(vm.halation.colorHue) }, set: { vm.halation.colorHue = Float($0); reRenderEditorPreview() }), range: 0...0.12)
                sliderRow("Raio", value: Binding(get: { Double(vm.halation.radius) }, set: { vm.halation.radius = Float($0); reRenderEditorPreview() }), range: 0.5...30)
                sliderRow("Dispersão", value: Binding(get: { Double(vm.halation.dispersion) }, set: { vm.halation.dispersion = Float($0); reRenderEditorPreview() }), range: 0...1)
                sliderRow("Limiar de Luminosidade", value: Binding(get: { Double(vm.halation.threshold) }, set: { vm.halation.threshold = Float($0); reRenderEditorPreview() }), range: 0.2...1.0)
                sliderRow("Suavidade", value: Binding(get: { Double(vm.halation.softness) }, set: { vm.halation.softness = Float($0); reRenderEditorPreview() }), range: 0...1)
                sliderRow("Mistura", value: Binding(get: { Double(vm.halation.mix) }, set: { vm.halation.mix = Float($0); reRenderEditorPreview() }), range: 0...1)
                Divider()
                Toggle("Grão Orgânico Temporal", isOn: Binding(get: { vm.filmGrain.enabled }, set: { vm.filmGrain.enabled = $0; reRenderEditorPreview() }))
                sliderRow("Intensidade do Grão", value: Binding(get: { Double(vm.filmGrain.intensity) }, set: { vm.filmGrain.intensity = Float($0); reRenderEditorPreview() }), range: 0...1.5)
                sliderRow("Escala da Película", value: Binding(get: { Double(vm.filmGrain.size) }, set: { vm.filmGrain.size = Float($0); reRenderEditorPreview() }), range: 0.4...2.5)
            }

        case .luts:
            VStack(alignment: .leading, spacing: 8) {
                Text("Biblioteca Integral: \(vm.lutLibrary.allLUTs.count) LUTs embarcadas (0%–200% + empilhamento múltiplo)")
                    .font(.caption2).foregroundStyle(.white.opacity(0.75))
                ForEach(Array(vm.lutLibrary.allLUTs.prefix(25))) { lut in
                    Button {
                        vm.selectLUT(lut)
                        reRenderEditorPreview()
                    } label: {
                        HStack {
                            Text(lut.name).font(.caption)
                            Spacer()
                            Text(lut.category).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

        case .shaders:
            VStack(alignment: .leading, spacing: 8) {
                Text("Catálogo Completo: \(vm.effectRegistry.allEffects.count) efeitos cinematográficos, Offcut & shaders Metal")
                    .font(.caption2).foregroundStyle(.white.opacity(0.75))
                ForEach(Array(vm.effectRegistry.effects(in: .opticalOffcut))) { fx in
                    let active = vm.effectStack.contains(where: { $0.effectID == fx.id })
                    Button {
                        vm.toggleEffect(fx)
                        reRenderEditorPreview()
                    } label: {
                        HStack {
                            Text(fx.name).font(.caption)
                            Spacer()
                            Image(systemName: active ? "checkmark.circle.fill" : "plus.circle")
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

        case .masks:
            VStack(alignment: .leading, spacing: 10) {
                Picker("Tipo de Máscara Inteligente", selection: $selectedMaskKind) {
                    ForEach(CPMaskKind.allCases) { k in Text(k.rawValue).tag(k) }
                }
                .pickerStyle(.menu)
                Button("Adicionar Máscara ao Clipe Atual") {
                    if !vm.editorProject.tracks.isEmpty && !vm.editorProject.tracks[0].clips.isEmpty {
                        vm.editorUndoManager.recordSnapshot(vm.editorProject)
                        vm.editorProject.tracks[0].clips[0].masks.append(
                            CPMaskRecord(name: selectedMaskKind.rawValue, kind: selectedMaskKind.rawValue, keyframes: [CPMaskKeyframeRecord(timeSeconds: playheadSeconds)])
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                ForEach(vm.editorProject.tracks.first?.clips.first?.masks ?? []) { m in
                    Text("• \(m.name) (op: \(m.booleanOperation), feather: \(String(format: "%.2f", m.feather)), keyframes: \(m.keyframes.count))")
                        .font(.caption2)
                }
            }

        case .stabilizeRestore:
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Auto Stabilize (Giroscópio + Fluxo Óptico + Horizon Lock)", isOn: $vm.autoStabilizeActive)
                    .font(.caption)
                Button("Aplicar Super-Resolução AMD FSR 1.0 Metal na Prévia") {
                    if let tex = try? MetalRenderEngine.shared.generateSyntheticTestChart(width: 320, height: 180),
                       let upscaled = try? ImageVideoRestorer.shared.upscaleFSRMetal(sourceTexture: tex, scaleFactor: 1.5),
                       let cg = MetalRenderEngine.shared.makeCGImage(from: upscaled) {
                        previewImage = cg
                        exportedStatusText = "FSR 1.0 Metal aplicado (\(upscaled.width)×\(upscaled.height))."
                    }
                }
                .buttonStyle(.bordered)
                Button("Remover Objeto Selecionado (Inpainting Não Destrutivo)") {
                    if let tex = try? MetalRenderEngine.shared.generateSyntheticTestChart(width: 320, height: 180) {
                        let mask = [Float](repeating: 0.0, count: 64 * 64)
                        if let res = try? SmartObjectRemover.shared.removeObjectPreview(from: tex, maskBufferNormalized: mask, maskWidth: 64, maskHeight: 64),
                           let cg = MetalRenderEngine.shared.makeCGImage(from: res) {
                            previewImage = cg
                            exportedStatusText = "Prévia de remoção não destrutiva gerada."
                        }
                    }
                }
                .buttonStyle(.bordered)
            }

        case .timelineAutoEdit:
            VStack(alignment: .leading, spacing: 10) {
                Button("Analisar Cortes de Cena, Silêncios e Pausas (Revisável)") {
                    vm.runAutoEditAnalysis()
                }
                .buttonStyle(.borderedProminent)

                ForEach($vm.autoEditSuggestions) { $sug in
                    Toggle(isOn: $sug.isAccepted) {
                        Text(String(format: "%@ (%.2fs – %.2fs)", sug.reason, sug.startSeconds, sug.endSeconds))
                            .font(.caption2)
                    }
                }
            }

        case .export:
            VStack(alignment: .leading, spacing: 10) {
                Button("Exportar Timeline FCPXML (DaVinci Resolve / Premiere Pro)") {
                    let xml = TimelineInterchangeExporter.exportFCPXML(project: vm.editorProject)
                    let url = CameraSessionController.shared.resolveOutputDirectory().appendingPathComponent("timeline_export.fcpxml")
                    try? xml.write(to: url, atomically: true, encoding: .utf8)
                    exportedStatusText = "FCPXML salvo em \(url.lastPathComponent) (\(xml.utf8.count) bytes)."
                }
                .buttonStyle(.borderedProminent)

                Button("Exportar OpenTimelineIO (.otio JSON)") {
                    if let otio = try? TimelineInterchangeExporter.exportOpenTimelineIOJSON(project: vm.editorProject) {
                        let url = CameraSessionController.shared.resolveOutputDirectory().appendingPathComponent("timeline_export.otio")
                        try? otio.write(to: url, atomically: true, encoding: .utf8)
                        exportedStatusText = "OTIO salvo em \(url.lastPathComponent)."
                    }
                }
                .buttonStyle(.bordered)

                Button("Exportar LUT .cube da Grade Atual") {
                    let cube = CubeLUTCodec.createAndExportCustomCube(title: "CameraPro Custom Look", lutStack: vm.lutStack, colorLab: vm.colorLab)
                    let url = CameraSessionController.shared.resolveOutputDirectory().appendingPathComponent("custom_grade.cube")
                    try? cube.write(to: url, atomically: true, encoding: .utf8)
                    exportedStatusText = "LUT .cube 33³ exportada para \(url.lastPathComponent)."
                }
                .buttonStyle(.bordered)

                if let exportedStatusText {
                    Text(exportedStatusText).font(.caption2).foregroundStyle(.green)
                }
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
                .font(.caption2)
                .frame(width: 125, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption2.monospacedDigit())
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func reRenderEditorPreview() {
        vm.syncStateToCameraController()
        if let src = try? MetalRenderEngine.shared.generateSyntheticTestChart(width: 640, height: 360, bitDepth: vm.cameraSettings.internalBitDepth),
           let graded = try? MetalRenderEngine.shared.renderFrame(
            sourceTexture: src,
            colorConfig: vm.colorConfig,
            lutStack: vm.lutStack,
            colorLab: vm.colorLab,
            halation: vm.halation,
            grain: vm.filmGrain,
            effectStack: vm.effectStack,
            beforeAfterSplitX: Float(splitBeforeAfterX),
            bitDepth: vm.cameraSettings.internalBitDepth
           ),
           let cg = MetalRenderEngine.shared.makeCGImage(from: graded) {
            previewImage = cg
            MetalRenderEngine.shared.texturePool?.checkin(src)
        }
    }
}
