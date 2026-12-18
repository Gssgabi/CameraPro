import SwiftUI
import UniformTypeIdentifiers
import CPCoreModels
import CPLUTEngine
import CPCameraCapture
import CPEditor
import CPDesignSystem

struct BatchProcessingView: View {
    @EnvironmentObject private var vm: CameraProViewModel
    @State private var useIndividualAutoMode = true
    @State private var syncStabilize = true

    var body: some View {
        NavigationStack {
            List {
                Section("Configuração de Lote Não Destrutivo") {
                    Toggle("Auto Mode Individual por Arquivo", isOn: $useIndividualAutoMode)
                    Toggle("Aplicar Auto Stabilize nos Vídeos", isOn: $syncStabilize)
                    Button("Executar Processamento em Lote (Demonstração Real GPU)") {
                        CPHaptics.impact(.medium)
                        vm.runBatchProcessingSample()
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !vm.batchResults.isEmpty {
                    Section("Resultados Processados (16-bit Float)") {
                        ForEach(vm.batchResults) { res in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(res.title).font(.headline)
                                Text(String(format: "EV: %+.2f · Kelvin: %.0fK · LUTs: %d · Decisões Auto: %d", res.appliedColorLab.exposureEV, res.appliedColorLab.temperatureKelvin, res.appliedLUTCount, res.autoDecisionCount))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Edição em Lote")
            .padding(.bottom, 64)
        }
    }
}

struct LibraryAndLUTsView: View {
    @EnvironmentObject private var vm: CameraProViewModel
    @State private var segment = 0
    @State private var searchQuery = ""
    @State private var selectedCategory = "Todas"
    @State private var onlyFavorites = false
    @State private var showFileImporter = false
    @State private var importMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("Seção", selection: $segment) {
                    Text("LUTs (\(vm.lutLibrary.allLUTs.count))").tag(0)
                    Text("Efeitos (\(vm.effectRegistry.allEffects.count))").tag(1)
                    Text("Mídia (\(vm.mediaLibrary.count))").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if segment == 0 {
                    lutsLibraryView
                } else if segment == 1 {
                    effectsCatalogView
                } else {
                    mediaGalleryView
                }
            }
            .navigationTitle("Biblioteca & LUTs")
            .padding(.bottom, 64)
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.data, .xml, .png, .tiff, .image],
                allowsMultipleSelection: true
            ) { result in
                handleImportedFiles(result)
            }
        }
    }

    private var lutsLibraryView: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Buscar LUT, filme Kodak/Fuji, Chromasmith...", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                Button {
                    showFileImporter = true
                } label: {
                    Label("Importar", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal)

            HStack {
                Picker("Categoria", selection: $selectedCategory) {
                    Text("Todas").tag("Todas")
                    ForEach(CPLUTCategory.allCases) { c in Text(c.rawValue).tag(c.rawValue) }
                }
                Toggle("Favoritos", isOn: $onlyFavorites).labelsHidden()
                Text("Fav").font(.caption)
            }
            .padding(.horizontal)

            if let importMessage {
                Text(importMessage).font(.caption).foregroundStyle(.green).padding(.horizontal)
            }

            let list = vm.lutLibrary.search(query: searchQuery, category: selectedCategory, onlyFavorites: onlyFavorites)
            List(list.prefix(120)) { lut in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(lut.name).font(.subheadline.weight(.semibold))
                        Text("\(lut.category) · \(lut.collection) · \(lut.license) · \(lut.dimension)³")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if !lut.companionAdjustments.isEmpty {
                            Text("Ajustes espaciais extras: \(lut.companionAdjustments.keys.sorted().joined(separator: ", "))")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    Button {
                        vm.lutLibrary.toggleFavorite(lut.id)
                    } label: {
                        Image(systemName: vm.lutLibrary.isFavorite(lut.id) ? "star.fill" : "star")
                            .foregroundStyle(.yellow)
                    }
                    .buttonStyle(.plain)

                    Button("Aplicar") {
                        vm.selectLUT(lut)
                        vm.selectedTab = 0
                    }
                    .buttonStyle(.bordered)
                }
            }
            .listStyle(.plain)
        }
    }

    private var effectsCatalogView: some View {
        VStack(spacing: 8) {
            TextField("Buscar efeitos cinematográficos, Offcut, Paper, ShadersKit, Harbeth...", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)

            let list = vm.effectRegistry.search(query: searchQuery)
            List(list.prefix(150)) { fx in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fx.name).font(.subheadline.weight(.medium))
                        Text("\(fx.category.rawValue) · \(fx.originRepo) (\(fx.license))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        vm.toggleFavoriteEffect(fx.id)
                    } label: {
                        Image(systemName: vm.favoriteEffectIDs.contains(fx.id) ? "heart.fill" : "heart")
                            .foregroundStyle(.pink)
                    }
                    .buttonStyle(.plain)

                    Button("Usar") {
                        vm.toggleEffect(fx)
                        vm.selectedTab = 0
                    }
                    .buttonStyle(.bordered)
                }
            }
            .listStyle(.plain)
        }
    }

    private var mediaGalleryView: some View {
        List {
            if vm.mediaLibrary.isEmpty {
                Text("Nenhuma gravação ou foto capturada ainda. Use a aba Câmera para gravar com sidecar não destrutivo.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(vm.mediaLibrary) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            if item.sidecarURL != nil {
                                Text("Não Destrutivo")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.25), in: Capsule())
                            }
                        }
                        if let score = item.bestTakeScore {
                            Text("Best-Take IA: \(Int(score.overallScore0To100))/100 — \(score.verdict)")
                                .font(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func handleImportedFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        var okCount = 0
        for url in urls {
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            do {
                if ext == "cube" {
                    let parsed = try CubeLUTCodec.parse(url: url)
                    _ = try vm.lutLibrary.registerRuntimeLUT(name: parsed.title, dimension: parsed.dimension, rgbFloat32Table: parsed.rgbFloat32)
                    okCount += 1
                } else if ext == "xmp" || ext == "lrtemplate" || ext == "dng" {
                    let preset = try LightroomPresetImporter.importPreset(from: url)
                    _ = try vm.lutLibrary.registerRuntimeLUT(
                        name: "\(preset.name) (\(preset.sourceFormat))",
                        dimension: preset.lutDimension,
                        rgbFloat32Table: preset.lutRGBFloat32,
                        companionAdjustments: preset.nonLUTSpatialSummary
                    )
                    okCount += 1
                } else if ext == "png" || ext == "tiff" || ext == "tif" {
                    let data = try Data(contentsOf: url)
                    let parsed = try HaldCLUTCodec.decodeHaldCLUT(data: data)
                    _ = try vm.lutLibrary.registerRuntimeLUT(name: url.deletingPathExtension().lastPathComponent, dimension: parsed.dimension, rgbFloat32Table: parsed.rgbFloat32)
                    okCount += 1
                }
            } catch {
                importMessage = "Erro ao importar \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        if okCount > 0 {
            importMessage = "\(okCount) arquivo(s) importado(s) com sucesso para a biblioteca!"
        }
    }
}
