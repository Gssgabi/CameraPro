import AVFoundation
import SwiftUI
import CPCoreModels
import CPColorManagement
import CPLUTEngine
import CPMetalPipeline
import CPCameraCapture
import CPAudioAndAI
import CPDesignSystem

struct CameraView: View {
    @EnvironmentObject private var vm: CameraProViewModel
    @State private var activeDrawer: CameraDrawerKind? = nil
    @State private var lutSearch: String = ""
    @State private var fxSearch: String = ""
    @State private var selectedLUTCategory: String = "Todas"

    enum CameraDrawerKind: String, CaseIterable, Identifiable {
        case exposureFocus = "ISO/Obturador/Foco"
        case whiteBalance = "WB Rabbit"
        case logColor = "Log & Cor"
        case luts = "LUTs"
        case effects = "Efeitos & Offcut"
        case scopesAndDual = "Scopes & Dual"
        case audioAndStream = "Áudio & Stream"

        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            ZStack {
                // 1. Prévia da Câmera em Destaque (Metal 16/32-bit Float)
                viewfinderSurface
                    .ignoresSafeArea()

                // 2. Teleprompter sincronizado com a voz (opcional)
                if vm.teleprompterActive {
                    teleprompterOverlay
                        .padding(.top, 70)
                }

                // 3. Guias de Enquadramento, Dual 16:9+9:16 & Horizonte Eletrônico
                if vm.showSafeGuides || vm.dualAspectActive || vm.showHorizonLevel {
                    monitoringGuidesOverlay(size: geo.size)
                }

                // 4. HUD Adaptativo (Horizontal ou Vertical preservando visibilidade central)
                VStack(spacing: 8) {
                    if vm.uiMode != .minimalist {
                        topTelemetrySlate(isLandscape: isLandscape)
                    }

                    Spacer()

                    if let msg = vm.statusBannerMessage {
                        Text(msg)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .cpAdaptiveGlass(.capsule)
                            .onTapGesture { vm.statusBannerMessage = nil }
                    }

                    if vm.showHistogram || vm.showWaveform || vm.showVectorscope {
                        scopesStrip
                    }

                    if let drawer = activeDrawer {
                        drawerContent(drawer)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    bottomControlDeck(isLandscape: isLandscape)
                        .padding(.bottom, 64)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
        }
    }

    @ViewBuilder
    private var viewfinderSurface: some View {
        ZStack {
            Color.black
            if let cg = vm.previewCGImage {
                Image(decorative: cg, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(x: 1.0, y: 1.0 / CGFloat(max(vm.anamorphicDeSqueeze, 1.0)))
            } else {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Inicializando Pipeline Metal 16-bit Float...")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }

    private func topTelemetrySlate(isLandscape: Bool) -> some View {
        HStack(spacing: 10) {
            // Indicador REC / Timecode SMPTE
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.isRecording ? Color.red : Color.green)
                    .frame(width: 8, height: 8)
                Text(vm.isRecording ? vm.timecodeText : vm.cameraSettings.logProfile.rawValue)
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .cpAdaptiveGlass(.capsule, tint: vm.isRecording ? .red : nil)

            if vm.uiMode == .professional {
                Text("\(Int(vm.cameraSettings.fps))fps · \(Int(vm.cameraSettings.bitrateMbps))M · \(Int(vm.wbKelvin))K")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)

                Spacer()

                // Indicadores de bateria, quedas, térmica e áudio
                HStack(spacing: 8) {
                    if vm.cameraSettings.preRecEnabled {
                        Text("PRÉ 6s")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.8), in: Capsule())
                    }
                    Label("\(vm.droppedFrames)", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(vm.droppedFrames > 0 ? .yellow : .white.opacity(0.6))
                    Label("\(vm.batteryLevelPercent)%", systemImage: "battery.100")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                }
            } else {
                Spacer()
            }

            // Seletor rápido Minimalista / Simples / Profissional
            Menu {
                ForEach(CPCameraInterfaceMode.allCases) { m in
                    Button(m.rawValue) {
                        CPHaptics.tick()
                        vm.uiMode = m
                    }
                }
            } label: {
                Image(systemName: "eye")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(7)
                    .cpAdaptiveGlass(.circle)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 14))
    }

    private func bottomControlDeck(isLandscape: Bool) -> some View {
        VStack(spacing: 8) {
            // Botões rápidos por categoria (modificáveis inclusive durante a gravação!)
            if vm.uiMode != .minimalist {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Botão Único Auto Mode Universal (Seção 14)
                        Button {
                            vm.toggleAutoModeUniversal()
                        } label: {
                            Label("Auto Pro", systemImage: "wand.and.stars")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(vm.autoModeActive ? .black : .white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(vm.autoModeActive ? Color.yellow : Color.white.opacity(0.14), in: Capsule())
                        }

                        ForEach(CameraDrawerKind.allCases) { kind in
                            if vm.uiMode == .simple && (kind == .scopesAndDual || kind == .audioAndStream) {
                                EmptyView()
                            } else {
                                let open = activeDrawer == kind
                                Button {
                                    CPHaptics.tick()
                                    withAnimation(.spring(response: 0.25)) {
                                        activeDrawer = open ? nil : kind
                                    }
                                } label: {
                                    Text(kind.rawValue)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(open ? vm.theme.accentColor : .white)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .cpAdaptiveGlass(.capsule, prominent: open, tint: open ? vm.theme.accentColor : nil)
                                }
                            }
                        }
                    }
                }
            }

            // Seletor de Lentes + Botão REC/Foto + Alternador Log/LUT
            HStack(spacing: 16) {
                // Lentes individuais detectadas
                HStack(spacing: 6) {
                    lensChip("0.5×", type: .builtInUltraWideCamera, zoom: 0.5)
                    lensChip("1×", type: .builtInWideAngleCamera, zoom: 1.0)
                    lensChip("2×", type: .builtInTelephotoCamera, zoom: 2.0)
                }
                .padding(4)
                .cpAdaptiveGlass(.capsule)

                Spacer()

                // Disparo de Foto (funciona também durante gravação!)
                Button {
                    vm.capturePhoto()
                } label: {
                    Image(systemName: "camera.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.white)
                }

                // Botão Principal REC Cinema
                Button {
                    vm.toggleRecording()
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(Color.white, lineWidth: 3)
                            .frame(width: 58, height: 58)
                        RoundedRectangle(cornerRadius: vm.isRecording ? 6 : 24)
                            .fill(Color.red)
                            .frame(width: vm.isRecording ? 24 : 46, height: vm.isRecording ? 24 : 46)
                    }
                }

                Spacer()

                // Preservação Não Destrutiva / Saída
                Menu {
                    ForEach(CPRecordingOutputMode.allCases, id: \.self) { m in
                        Button(m.rawValue) {
                            vm.cameraSettings.recordingOutputMode = m
                            vm.syncStateToCameraController()
                        }
                    }
                } label: {
                    Label("N-Destr.", systemImage: "shield.checkered")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .cpAdaptiveGlass(.capsule)
                }
            }
        }
    }

    private func lensChip(_ title: String, type: AVCaptureDevice.DeviceType, zoom: CGFloat) -> some View {
        let active = abs(vm.cameraSettings.zoomFactor - zoom) < 0.25
        return Button(title) {
            CPHaptics.tick()
            vm.cameraSettings.zoomFactor = zoom
            CameraSessionController.shared.switchLens(to: type)
        }
        .font(.caption2.weight(.bold))
        .foregroundStyle(active ? .black : .white)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(active ? Color.yellow : Color.clear, in: Capsule())
    }

    @ViewBuilder
    private func drawerContent(_ drawer: CameraDrawerKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(drawer.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button("Fechar") { activeDrawer = nil }
                    .font(.caption)
                    .foregroundStyle(vm.theme.accentColor)
            }

            switch drawer {
            case .exposureFocus:
                exposureFocusDrawer
            case .whiteBalance:
                whiteBalanceDrawer
            case .logColor:
                logColorDrawer
            case .luts:
                lutsDrawer
            case .effects:
                effectsDrawer
            case .scopesAndDual:
                scopesDualDrawer
            case .audioAndStream:
                audioStreamDrawer
            }
        }
        .padding(12)
        .frame(maxHeight: 245)
        .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 18), prominent: true)
    }

    private var exposureFocusDrawer: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text("ISO \(Int(vm.cameraSettings.iso))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 72, alignment: .leading)
                    Slider(value: Binding(
                        get: { Double(vm.cameraSettings.iso) },
                        set: { v in
                            vm.cameraSettings.iso = Float(v)
                            vm.cameraSettings.autoISO = false
                            CameraSessionController.shared.updateISOAndShutter(iso: Float(v), shutterSeconds: nil)
                        }
                    ), in: 32...3200)
                    Toggle("Auto", isOn: $vm.cameraSettings.autoISO).labelsHidden()
                }
                HStack {
                    Text("Ângulo \(Int(vm.cameraSettings.shutterAngleDegrees))°")
                        .font(.caption.monospacedDigit())
                        .frame(width: 82, alignment: .leading)
                    Slider(value: Binding(
                        get: { vm.cameraSettings.shutterAngleDegrees },
                        set: { v in
                            vm.cameraSettings.shutterAngleDegrees = v
                            CameraSessionController.shared.setShutterAngle(v)
                        }
                    ), in: 11.25...360)
                    Toggle("180° Auto", isOn: $vm.cameraSettings.autoMotionShutterEnabled)
                        .font(.caption2)
                }
                HStack {
                    Text(String(format: "Foco %.2f", vm.cameraSettings.focusPosition))
                        .font(.caption.monospacedDigit())
                        .frame(width: 72, alignment: .leading)
                    Slider(value: Binding(
                        get: { Double(vm.cameraSettings.focusPosition) },
                        set: { v in
                            vm.cameraSettings.focusPosition = Float(v)
                            CameraSessionController.shared.setFocus(lensPosition: Float(v), continuousAuto: false)
                        }
                    ), in: 0...1)
                    Button("Rack") {
                        CameraSessionController.shared.executeProgrammableRackFocus(keyframes: [
                            CPRackFocusKeyframe(lensPosition: 0.25, durationSeconds: 1.2),
                            CPRackFocusKeyframe(lensPosition: 0.85, durationSeconds: 1.2)
                        ])
                    }
                    .font(.caption2.bold())
                }
                HStack {
                    Picker("Codec", selection: $vm.cameraSettings.codec) {
                        ForEach(CPCaptureCodec.allCases) { c in Text(c.rawValue).tag(c) }
                    }
                    .pickerStyle(.menu)
                    Toggle("Open Gate 4:3", isOn: $vm.cameraSettings.openGateEnabled)
                        .font(.caption2)
                }
            }
            .foregroundStyle(.white)
        }
    }

    private var whiteBalanceDrawer: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Text("\(Int(vm.wbKelvin))K")
                        .font(.caption.monospacedDigit())
                        .frame(width: 56, alignment: .leading)
                    Slider(value: Binding(
                        get: { Double(vm.wbKelvin) },
                        set: { vm.applyWhiteBalance(kelvin: Float($0), tint: vm.wbTint) }
                    ), in: 2000...10000)
                }
                HStack {
                    Text("Tint \(Int(vm.wbTint))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 56, alignment: .leading)
                    Slider(value: Binding(
                        get: { Double(vm.wbTint) },
                        set: { vm.applyWhiteBalance(kelvin: vm.wbKelvin, tint: Float($0)) }
                    ), in: -150...150)
                }
                HStack(spacing: 8) {
                    Button("Cartão Branco") { vm.calibrateWithCard(targetReflectance: 0.90) }
                    Button("Cinza 18%") { vm.calibrateWithCard(targetReflectance: 0.18) }
                    Button(vm.wbMode == .locked ? "Destravar AWB" : "Travar AWB") { vm.toggleWhiteBalanceLock() }
                }
                .font(.caption2.weight(.semibold))
                .buttonStyle(.bordered)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(CPLightingPreset.allCases) { p in
                            Button(p.rawValue) { vm.applyWhiteBalancePreset(p) }
                                .font(.caption2)
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .foregroundStyle(.white)
        }
    }

    private var logColorDrawer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Perfil Log / Cor", selection: Binding(
                    get: { vm.cameraSettings.logProfile },
                    set: { prof in
                        vm.cameraSettings.logProfile = prof
                        vm.colorConfig.captureProfile = prof
                        vm.colorConfig.technicalLUTID = prof.associatedTechnicalLUTID
                        vm.syncStateToCameraController()
                    }
                )) {
                    ForEach(CPColorProfile.allCases) { p in Text(p.rawValue).tag(p) }
                }
                .pickerStyle(.menu)

                Text(vm.cameraSettings.logProfile.documentationSummary)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.8))

                HStack {
                    Text("Precisão Interna:")
                        .font(.caption2)
                    Picker("", selection: $vm.cameraSettings.internalBitDepth) {
                        ForEach(CPInternalBitDepthMode.allCases, id: \.self) { m in Text(m.rawValue).tag(m) }
                    }
                    .pickerStyle(.segmented)
                }
                Text("Captura: \(vm.capabilities.captureBitDepthSummary)")
                    .font(.caption2)
                    .foregroundStyle(.yellow.opacity(0.9))
            }
        }
    }

    private var lutsDrawer: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Buscar entre \(vm.lutLibrary.allLUTs.count) LUTs...", text: $lutSearch)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                Picker("", selection: $selectedLUTCategory) {
                    Text("Todas").tag("Todas")
                    ForEach(CPLUTCategory.allCases) { c in Text(c.rawValue).tag(c.rawValue) }
                }
                .frame(width: 110)
            }
            let filtered = Array(vm.lutLibrary.search(query: lutSearch, category: selectedLUTCategory).prefix(40))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(filtered) { lut in
                        let selected = vm.lutStack.contains(where: { $0.lutID == lut.id })
                        Button {
                            vm.selectLUT(lut, intensity: 1.0)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(lut.name)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(2)
                                Text("\(lut.category) · \(lut.license)")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            .frame(width: 120, height: 52, alignment: .leading)
                            .padding(6)
                            .background(selected ? vm.theme.accentColor.opacity(0.35) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let first = vm.lutStack.first, let idx = vm.lutStack.firstIndex(of: first) {
                HStack {
                    Text("Intensidade \(Int(first.intensity * 100))%")
                        .font(.caption2.monospacedDigit())
                    Slider(value: Binding(
                        get: { Double(vm.lutStack[idx].intensity) },
                        set: { vm.lutStack[idx].intensity = Float($0); vm.syncStateToCameraController() }
                    ), in: 0...2.0)
                }
            }
        }
    }

    private var effectsDrawer: some View {
        VStack(spacing: 8) {
            TextField("Buscar \(vm.effectRegistry.allEffects.count) efeitos, Offcut & shaders...", text: $fxSearch)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            HStack {
                Toggle("Halação", isOn: Binding(
                    get: { vm.halation.enabled },
                    set: { vm.halation.enabled = $0; if $0 && vm.halation.intensity == 0 { vm.halation.intensity = 0.55 }; vm.syncStateToCameraController() }
                ))
                .font(.caption2)
                if vm.halation.enabled {
                    Slider(value: Binding(
                        get: { Double(vm.halation.intensity) },
                        set: { vm.halation.intensity = Float($0); vm.syncStateToCameraController() }
                    ), in: 0...2.0)
                }
                Toggle("Grão", isOn: Binding(
                    get: { vm.filmGrain.enabled },
                    set: { vm.filmGrain.enabled = $0; if $0 && vm.filmGrain.intensity == 0 { vm.filmGrain.intensity = 0.35 }; vm.syncStateToCameraController() }
                ))
                .font(.caption2)
            }

            let items = Array(vm.effectRegistry.search(query: fxSearch).prefix(35))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { fx in
                        let active = vm.effectStack.contains(where: { $0.effectID == fx.id })
                        Button {
                            vm.toggleEffect(fx)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fx.name).font(.caption2.weight(.semibold)).lineLimit(2)
                                Text(fx.category.rawValue).font(.system(size: 9)).foregroundStyle(.white.opacity(0.65))
                            }
                            .frame(width: 120, height: 48, alignment: .leading)
                            .padding(6)
                            .background(active ? vm.theme.accentColor.opacity(0.35) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var scopesDualDrawer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Toggle("Waveform", isOn: $vm.showWaveform)
                    Toggle("Vectorscope", isOn: $vm.showVectorscope)
                    Toggle("Histograma", isOn: $vm.showHistogram)
                }
                HStack {
                    Toggle("False Color", isOn: Binding(get: { vm.falseColorEnabled }, set: { vm.falseColorEnabled = $0; vm.syncStateToCameraController() }))
                    Toggle("Zebras", isOn: Binding(get: { vm.zebrasEnabled }, set: { vm.zebrasEnabled = $0; vm.syncStateToCameraController() }))
                    Toggle("Focus Peaking", isOn: Binding(get: { vm.focusPeakingEnabled }, set: { vm.focusPeakingEnabled = $0; vm.syncStateToCameraController() }))
                }
                HStack {
                    Toggle("Dual 16:9 + 9:16", isOn: $vm.dualAspectActive)
                    Toggle("Pré-REC 6s", isOn: Binding(get: { vm.cameraSettings.preRecEnabled }, set: { vm.cameraSettings.preRecEnabled = $0; vm.syncStateToCameraController() }))
                    Toggle("Teleprompter", isOn: $vm.teleprompterActive)
                }
            }
            .font(.caption2)
        }
    }

    private var audioStreamDrawer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(format: "Áudio 32-bit Float · L: %.1fdB  R: %.1fdB  Safety -12dB: %.1fdB", vm.audioMeters.peakLeftDB, vm.audioMeters.peakRightDB, vm.audioMeters.safetyTrackPeakDB))
                .font(.caption2.monospacedDigit())
            HStack {
                Text("RNNoise Voz:")
                    .font(.caption2)
                Slider(value: Binding(
                    get: { Double(vm.audioSettings.rnnoiseStrength) },
                    set: { vm.audioSettings.rnnoiseStrength = Float($0); ProAudioEngine.shared.updateSettings(vm.audioSettings) }
                ), in: 0...1)
            }
            Toggle("Gravar WAV 24-bit Separado (48/96 kHz)", isOn: $vm.audioSettings.recordSeparateWAV)
                .font(.caption2)
            Toggle("Pista de Segurança -12 dB", isOn: $vm.audioSettings.enableSafetyTrackMinus12DB)
                .font(.caption2)
        }
    }

    private var scopesStrip: some View {
        HStack(spacing: 8) {
            if let s = vm.scopes {
                if vm.showHistogram {
                    CPScopeHistogramShape(binsR: s.histogramR, binsG: s.histogramG, binsB: s.histogramB, binsLuma: s.histogramLuma)
                        .frame(width: 120, height: 52)
                        .padding(4)
                        .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 8))
                }
                if vm.showWaveform {
                    VStack(spacing: 2) {
                        Text("WAVEFORM")
                            .font(.system(size: 8, weight: .bold))
                        Text(String(format: "Luma %.0f%% · Clip %.1f%%", s.averageLuma * 100, s.highlightClipFraction * 100))
                            .font(.system(size: 9, design: .monospaced))
                    }
                    .padding(6)
                    .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 8))
                }
                if vm.showVectorscope {
                    Text("VECTORSCOPE\nSkin-Line OK")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .padding(6)
                        .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 8))
                }
            }
            Spacer()
        }
    }

    private func monitoringGuidesOverlay(size: CGSize) -> some View {
        ZStack {
            if vm.showSafeGuides {
                let inset = size.width * CGFloat(vm.safeMarginPercent / 100.0)
                Rectangle()
                    .strokeBorder(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .padding(inset)
            }
            if vm.dualAspectActive {
                let verticalWidth = size.height * (9.0 / 16.0) * 0.65
                Rectangle()
                    .strokeBorder(Color.yellow.opacity(0.85), lineWidth: 1.5)
                    .frame(width: min(verticalWidth, size.width * 0.7), height: size.height * 0.65)
                    .overlay(alignment: .topLeading) {
                        Text("9:16 Vertical").font(.system(size: 9, weight: .bold)).foregroundStyle(.yellow).padding(4)
                    }
            }
            if vm.showHorizonLevel {
                Rectangle()
                    .fill(Color.green.opacity(0.6))
                    .frame(width: 90, height: 1.5)
            }
        }
        .allowsHitTesting(false)
    }

    private var teleprompterOverlay: some View {
        VStack(spacing: 6) {
            Text("TELEPROMPTER VOZ OFFLINE")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.yellow)
            Text(vm.teleprompterScript)
                .font(.callout.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(4)
        }
        .padding(12)
        .frame(maxWidth: 420)
        .cpAdaptiveGlass(.roundedRectangle(cornerRadius: 14))
    }
}
