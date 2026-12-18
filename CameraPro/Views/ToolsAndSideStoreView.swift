import SwiftUI
import CPCoreModels
import CPStreamingAndRemote
import CPDesignSystem

struct ToolsAndSideStoreView: View {
    @EnvironmentObject private var vm: CameraProViewModel
    @State private var rtmpURLString = "rtmp://live.twitch.tv/app/"
    @State private var streamProto: CPStreamProtocol = .rtmp
    @State private var showCreditsSheet = false

    var body: some View {
        NavigationStack {
            List {
                // 1. Hardware Real e Capacidades (Seções 4, 6, 46)
                Section("Hardware Detectado & Capacidades Reais") {
                    row("Modelo", vm.capabilities.marketingModelName + " (\(vm.capabilities.machineIdentifier))")
                    row("GPU Metal", vm.capabilities.gpuFamilySummary)
                    row("Precisão Interna", vm.capabilities.recommendedInternalPrecision)
                    row("Captura Suportada", vm.capabilities.captureBitDepthSummary)
                    row("Exportação", vm.capabilities.exportBitDepthSummary)
                    row("Log Recomendado", vm.capabilities.recommendedDefaultLogMode)
                    row("Apple Log Nativo", vm.capabilities.supportsNativeAppleLog ? "Sim" : "Não (usa CPLog10 / HLG 10-bit)")
                    row("HLG 10-bit → CPLog10", vm.capabilities.supports10BitHLGToCPLog10 ? "Ativo (ideal iPhone 12 Pro+)" : "Fallback SDR 8-bit")
                    row("Liquid Glass", vm.capabilities.adaptiveGlassStrategy)
                    Text(vm.capabilities.proResRAWHonestDisclosure)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                // 2. Aparência & Temas
                Section("Design & Personalização") {
                    Picker("Tema Visual", selection: $vm.theme) {
                        ForEach(CPUIAppearanceTheme.allCases) { t in Text(t.rawValue).tag(t) }
                    }
                    Picker("Modo de Interface", selection: $vm.uiMode) {
                        ForEach(CPCameraInterfaceMode.allCases) { m in Text(m.rawValue).tag(m) }
                    }
                    Toggle("Guias Safe Margins", isOn: $vm.showSafeGuides)
                }

                // 3. Controle Remoto & Transmissão ao Vivo (Seções 25, 31)
                Section("Controle Remoto (Windows/Mac/Celular) & SunCalc") {
                    Toggle("Web Studio Local Wi-Fi (:8080)", isOn: Binding(
                        get: { vm.webStudioActive },
                        set: { on in
                            if on {
                                try? RemoteControlHub.shared.startWebStudio(port: 8080)
                                vm.webStudioActive = true
                            } else {
                                RemoteControlHub.shared.stopWebStudio()
                                vm.webStudioActive = false
                            }
                        }
                    ))
                    if vm.webStudioActive {
                        Text("Abra no navegador do Windows/PC na mesma rede Wi-Fi: http://<IP-do-iPhone>:8080")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
                    row("Sol Agora (SunCalc)", String(format: "Az %.1f° · Alt %.1f° — %@", vm.sunCoords.azimuthDegrees, vm.sunCoords.altitudeDegrees, vm.sunCoords.phaseDescription))
                }

                Section("Transmissão ao Vivo (RTMP / SRT)") {
                    Picker("Protocolo", selection: $streamProto) {
                        Text("RTMP / RTMPS").tag(CPStreamProtocol.rtmp)
                        Text("SRT Baixa Latência").tag(CPStreamProtocol.srt)
                    }
                    TextField("URL do servidor RTMP/SRT", text: $rtmpURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button(vm.streamTelemetry.isLive ? "Parar Stream" : "Iniciar Stream com LUTs") {
                            if vm.streamTelemetry.isLive {
                                LiveStreamEngine.shared.stopStream()
                            } else if let url = URL(string: rtmpURLString) {
                                LiveStreamEngine.shared.startStream(url: url, protocolKind: streamProto)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        Spacer()
                        Text(vm.streamTelemetry.statusMessage).font(.caption2)
                    }
                }

                // 4. Sideload & Renovação Gratuita 7 Dias SideStore (Seção 47)
                Section("Instalação Gratuita & Renovação SideStore (7 dias)") {
                    Text("Assinatura gratuita sem jailbreak expira a cada 7 dias. Para renovar sem computador usando SideStore:")
                        .font(.caption2)
                    Text("1. Ative a VPN local (StosVPN / WireGuard) no iPhone.\n2. Abra o SideStore → Meus Apps → toque em Renovar Tudo (ou automatize no app Atalhos da Apple a cada 5 dias).\n3. Caso a automação falhe, abra o SideStore manualmente no iPhone conectado ao Wi-Fi com a VPN ativa e renove o Câmera Pro antes do 7º dia.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                // 5. Créditos e Licenças (Seções 9 e 50)
                Section("Licença, Créditos & Repositórios") {
                    row("Licença Combinada", "GPL-3.0-or-later")
                    row("Total de LUTs Embarcadas", "\(vm.lutLibrary.allLUTs.count)")
                    row("Total de Shaders & Efeitos", "\(vm.effectRegistry.allEffects.count)")
                    Button("Ver Créditos e Licenças Completos") {
                        showCreditsSheet = true
                    }
                }
            }
            .navigationTitle("Pro, Remoto & SideStore")
            .padding(.bottom, 64)
            .sheet(isPresented: $showCreditsSheet) {
                CreditsAndLicensesSheet()
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(v).font(.caption.weight(.medium)).multilineTextAlignment(.trailing)
        }
    }
}

struct CreditsAndLicensesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Licença Geral") {
                    Text("Câmera Pro é software livre licenciado sob GPL-3.0-or-later. Nenhuma API paga, marca-d'água ou assinatura comercial.")
                        .font(.caption)
                }
                Section("Coleções & Projetos Integrados") {
                    Text("• VideoEditorKit (didisouzacosta — MIT): Referência visual e Adaptive Glass.")
                    Text("• Chromasmith (TareqAmeer/Chroma-App — GPL-3.0): 137 looks de filme calibrados.")
                    Text("• EmulsionPresets (peva3 — MIT): 451 presets Lightroom compilados com preservação de grão/claridade/dehaze.")
                    Text("• OpenSourceLuts (Norton0924 — CC-BY-SA-4.0 / MIT): 154 LUTs de 16 bits (Spektrafilm, Spectral Film LUT, RawTherapee).")
                    Text("• G'MIC Film LUTs (YahiaAngelo/Film-Luts — MIT): 296 LUTs de simulação analógica.")
                    Text("• YOYO-Camera (MIT), Film-Camera-IOS (MIT), slaycamera/luts (CC-BY-4.0), Harbeth (MIT).")
                    Text("• Shaders Metal: Paper Shaders Swift (Apache-2.0), ShadersKit (MIT), Harbeth (MIT), BBMetalImage (MIT), FSR Metal (MIT), RIFE Metal (Apache-2.0), Postprocessing (Zlib).")
                    Text("• Áudio & IA Offline: Xiph RNNoise (BSD-3-Clause), AudioKit (MIT), SignalKit (MIT), Whisper.cpp (MIT), Open-Prompter/Textream/Reeb (MIT), SunCalc (MIT), OpenColorIO (BSD-3), OpenTimelineIO (Apache-2.0), Gyroflow math (GPL-3), Focus-Stack (MIT), HDRMerge (GPL-3).")
                }
                .font(.caption2)
            }
            .navigationTitle("Créditos & Licenças")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
    }
}
