import Foundation
import Metal
import simd
import CPCoreModels
import CPColorManagement

public enum CPLUTCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case cinema = "Cinema"
    case analogFilm = "Filme analógico"
    case kodak = "Kodak"
    case fujifilm = "Fujifilm"
    case vintage = "Vintage"
    case portrait = "Retrato"
    case blackAndWhite = "Preto e branco"
    case documentary = "Documentário"
    case night = "Noturno"
    case skinTones = "Tons de pele"
    case creative = "Criativo"
    case hdr = "HDR"
    case logConversion = "Conversão Log"
    case monitoring = "Monitoramento"
    case rec709 = "Rec.709"

    public var id: String { rawValue }
}

public struct CPLUTCatalogEntry: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: String
    public let collection: String
    public let originRepo: String
    public let license: String
    public let authorCredit: String
    public let dimension: Int
    public let isTechnical: Bool
    public let inputProfile: String
    public let outputProfile: String
    public let companionAdjustments: [String: Double]
    public let byteOffset: Int
    public let byteLength: Int

    public init(
        id: String,
        name: String,
        category: String,
        collection: String,
        originRepo: String,
        license: String,
        authorCredit: String,
        dimension: Int,
        isTechnical: Bool,
        inputProfile: String,
        outputProfile: String,
        companionAdjustments: [String: Double] = [:],
        byteOffset: Int = 0,
        byteLength: Int = 0
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.collection = collection
        self.originRepo = originRepo
        self.license = license
        self.authorCredit = authorCredit
        self.dimension = dimension
        self.isTechnical = isTechnical
        self.inputProfile = inputProfile
        self.outputProfile = outputProfile
        self.companionAdjustments = companionAdjustments
        self.byteOffset = byteOffset
        self.byteLength = byteLength
    }
}

private struct CPLUTManifestDTO: Codable {
    let version: Int
    let totalCount: Int
    let luts: [CPLUTCatalogEntry]
}

public enum CPLUTError: Error, LocalizedError {
    case packNotFound
    case invalidMagicHeader
    case invalidLUTDimensions
    case malformedCubeFile(String)
    case malformedXMPOrPreset(String)
    case invalidHaldCLUTImage

    public var errorDescription: String? {
        switch self {
        case .packNotFound: return "Arquivo CameraProLUTs.lutpack não encontrado no bundle."
        case .invalidMagicHeader: return "Cabeçalho inválido no arquivo binário de LUTs."
        case .invalidLUTDimensions: return "Dimensão 3D inválida para tabela LUT."
        case .malformedCubeFile(let msg): return "Arquivo .cube inválido: \(msg)"
        case .malformedXMPOrPreset(let msg): return "Preset Lightroom inválido: \(msg)"
        case .invalidHaldCLUTImage: return "Imagem HaldCLUT inválida ou dimensões incompatíveis."
        }
    }
}

/// Biblioteca integral de LUTs carregada sob demanda via mapeamento de memória (`mappedIfSafe`) e cache LRU de texturas 3D Metal FP16.
public final class CPLUTLibrary: @unchecked Sendable {
    public static let shared = CPLUTLibrary()

    private let lock = NSLock()
    private var mappedPackData: Data?
    private var entriesByID: [String: CPLUTCatalogEntry] = [:]
    private var orderedEntries: [CPLUTCatalogEntry] = []
    private var customTablesFloat32: [String: (dim: Int, data: [Float])] = [:]
    private var favoriteIDs: Set<String>
    private var lruKeys: [String] = []
    private var cachedTextures: [String: MTLTexture] = [:]
    private let maxCachedTextures = 32
    private let favoritesStorageKey = "com.camerapro.lut.favorites"

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: favoritesStorageKey) ?? []
        self.favoriteIDs = Set(saved)
        loadFromMainBundleIfPresent()
    }

    public var allLUTs: [CPLUTCatalogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return orderedEntries
    }

    public func entry(for id: String) -> CPLUTCatalogEntry? {
        lock.lock()
        defer { lock.unlock() }
        return entriesByID[id]
    }

    public func luts(in category: String?) -> [CPLUTCatalogEntry] {
        guard let category, !category.isEmpty, category != "Todas" else {
            return allLUTs
        }
        return allLUTs.filter { $0.category.caseInsensitiveCompare(category) == .orderedSame }
    }

    public func search(query: String, category: String? = nil, onlyFavorites: Bool = false) -> [CPLUTCatalogEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = luts(in: category)
        return base.filter { entry in
            if onlyFavorites && !isFavorite(entry.id) { return false }
            if q.isEmpty { return true }
            return entry.name.lowercased().contains(q)
                || entry.collection.lowercased().contains(q)
                || entry.originRepo.lowercased().contains(q)
                || entry.category.lowercased().contains(q)
        }
    }

    public func isFavorite(_ lutID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return favoriteIDs.contains(lutID)
    }

    public func toggleFavorite(_ lutID: String) {
        lock.lock()
        if favoriteIDs.contains(lutID) {
            favoriteIDs.remove(lutID)
        } else {
            favoriteIDs.insert(lutID)
        }
        UserDefaults.standard.set(Array(favoriteIDs), forKey: favoritesStorageKey)
        lock.unlock()
    }

    public func loadPack(catalogURL: URL, packURL: URL) throws {
        let catalogData = try Data(contentsOf: catalogURL)
        let manifest = try JSONDecoder().decode(CPLUTManifestDTO.self, from: catalogData)
        let mapped = try Data(contentsOf: packURL, options: .mappedIfSafe)
        guard mapped.count >= 12, String(data: mapped.subdata(in: 0..<4), encoding: .ascii) == "CPLP" else {
            throw CPLUTError.invalidMagicHeader
        }
        lock.lock()
        self.mappedPackData = mapped
        for entry in manifest.luts {
            if entriesByID[entry.id] == nil {
                orderedEntries.append(entry)
            }
            entriesByID[entry.id] = entry
        }
        lock.unlock()
    }

    private func loadFromMainBundleIfPresent() {
        let catCandidates = [
            Bundle.main.url(forResource: "CameraProLUTCatalog", withExtension: "json"),
            Bundle.main.url(forResource: "CameraProLUTCatalog", withExtension: "json", subdirectory: "LUTPack"),
            Bundle.main.url(forResource: "CameraProLUTCatalog", withExtension: "json", subdirectory: "Resources/LUTPack"),
        ].compactMap { $0 }
        let packCandidates = [
            Bundle.main.url(forResource: "CameraProLUTs", withExtension: "lutpack"),
            Bundle.main.url(forResource: "CameraProLUTs", withExtension: "lutpack", subdirectory: "LUTPack"),
            Bundle.main.url(forResource: "CameraProLUTs", withExtension: "lutpack", subdirectory: "Resources/LUTPack"),
        ].compactMap { $0 }

        if let catURL = catCandidates.first, let packURL = packCandidates.first {
            try? loadPack(catalogURL: catURL, packURL: packURL)
        }
    }

    public func registerRuntimeLUT(
        id: String = "user_\(UUID().uuidString.prefix(8))",
        name: String,
        category: String = CPLUTCategory.creative.rawValue,
        collection: String = "Importadas pelo Usuário",
        originRepo: String = "Importação Local do Usuário",
        license: String = "Uso Pessoal / Usuário",
        dimension: Int,
        rgbFloat32Table: [Float],
        companionAdjustments: [String: Double] = [:]
    ) throws -> CPLUTCatalogEntry {
        guard rgbFloat32Table.count == dimension * dimension * dimension * 3 else {
            throw CPLUTError.invalidLUTDimensions
        }
        let entry = CPLUTCatalogEntry(
            id: id,
            name: name,
            category: category,
            collection: collection,
            originRepo: originRepo,
            license: license,
            authorCredit: "Usuário / Importação Local",
            dimension: dimension,
            isTechnical: false,
            inputProfile: "Rec.709 / sRGB",
            outputProfile: "Rec.709 / sRGB",
            companionAdjustments: companionAdjustments,
            byteOffset: 0,
            byteLength: 0
        )
        lock.lock()
        customTablesFloat32[id] = (dimension, rgbFloat32Table)
        if entriesByID[id] == nil {
            orderedEntries.insert(entry, at: 0)
        }
        entriesByID[id] = entry
        cachedTextures.removeValue(forKey: id)
        lock.unlock()
        return entry
    }

    /// Lê sob demanda os valores RGBA Float16 de uma única LUT sem carregar o pacote inteiro em RAM.
    public func loadRGBAFloat16Data(for lutID: String) -> (dimension: Int, rgbaFloat16: [UInt16])? {
        lock.lock()
        let entry = entriesByID[lutID]
        let custom = customTablesFloat32[lutID]
        let pack = mappedPackData
        lock.unlock()

        if let custom {
            let count = custom.dim * custom.dim * custom.dim
            var out = [UInt16](repeating: 0, count: count * 4)
            let oneF16 = CPHalfFloatCodec.floatToHalf(1.0)
            for i in 0..<count {
                out[i * 4 + 0] = CPHalfFloatCodec.floatToHalf(custom.data[i * 3 + 0])
                out[i * 4 + 1] = CPHalfFloatCodec.floatToHalf(custom.data[i * 3 + 1])
                out[i * 4 + 2] = CPHalfFloatCodec.floatToHalf(custom.data[i * 3 + 2])
                out[i * 4 + 3] = oneF16
            }
            return (custom.dim, out)
        }

        guard let entry, let pack, entry.byteOffset + entry.byteLength <= pack.count, entry.byteLength > 0 else {
            return nil
        }

        let count = entry.dimension * entry.dimension * entry.dimension
        guard entry.byteLength == count * 3 * 2 else { return nil }

        var rgba = [UInt16](repeating: CPHalfFloatCodec.floatToHalf(1.0), count: count * 4)
        pack.withUnsafeBytes { rawBuf in
            let ptr = rawBuf.baseAddress!.advanced(by: entry.byteOffset).assumingMemoryBound(to: UInt16.self)
            for i in 0..<count {
                rgba[i * 4 + 0] = ptr[i * 3 + 0]
                rgba[i * 4 + 1] = ptr[i * 3 + 1]
                rgba[i * 4 + 2] = ptr[i * 3 + 2]
            }
        }
        return (entry.dimension, rgba)
    }

    public func loadFloat32RGBTable(for lutID: String) -> (dimension: Int, rgbFloat32: [Float])? {
        lock.lock()
        if let custom = customTablesFloat32[lutID] {
            lock.unlock()
            return (custom.dim, custom.data)
        }
        lock.unlock()

        guard let loaded = loadRGBAFloat16Data(for: lutID) else { return nil }
        let (dim, rgba16) = (loaded.dimension, loaded.rgbaFloat16)
        let count = dim * dim * dim
        var out = [Float](repeating: 0, count: count * 3)
        for i in 0..<count {
            out[i * 3 + 0] = CPHalfFloatCodec.halfToFloat(rgba16[i * 4 + 0])
            out[i * 3 + 1] = CPHalfFloatCodec.halfToFloat(rgba16[i * 4 + 1])
            out[i * 3 + 2] = CPHalfFloatCodec.halfToFloat(rgba16[i * 4 + 2])
        }
        return (dim, out)
    }

    /// Retorna textura Metal 3D (.rgba16Float) com cache LRU limitado.
    public func metalTexture3D(for lutID: String, device: MTLDevice) -> MTLTexture? {
        lock.lock()
        if let hit = cachedTextures[lutID] {
            lruKeys.removeAll { $0 == lutID }
            lruKeys.append(lutID)
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let loaded = loadRGBAFloat16Data(for: lutID) else { return nil }
        let (dim, rgba16) = (loaded.dimension, loaded.rgbaFloat16)
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba16Float
        desc.width = dim
        desc.height = dim
        desc.depth = dim
        desc.usage = [.shaderRead]
        #if targetEnvironment(simulator)
        desc.storageMode = .shared
        #else
        desc.storageMode = .shared
        #endif

        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        let region = MTLRegionMake3D(0, 0, 0, dim, dim, dim)
        rgba16.withUnsafeBytes { bytes in
            texture.replace(
                region: region,
                mipmapLevel: 0,
                slice: 0,
                withBytes: bytes.baseAddress!,
                bytesPerRow: dim * 8,
                bytesPerImage: dim * dim * 8
            )
        }

        lock.lock()
        cachedTextures[lutID] = texture
        lruKeys.append(lutID)
        while lruKeys.count > maxCachedTextures {
            let evicted = lruKeys.removeFirst()
            cachedTextures.removeValue(forKey: evicted)
        }
        lock.unlock()
        return texture
    }

    /// Avalia a LUT em CPU com suporte a intensidade de 0% a 200% (0.0...2.0).
    public static func sampleTrilinear(
        rgb: SIMD3<Float>,
        dimension dim: Int,
        rgbTable: [Float],
        intensity: Float
    ) -> SIMD3<Float> {
        let clamped = simd_clamp(rgb, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
        let scale = Float(dim - 1)
        let rf = clamped.x * scale
        let gf = clamped.y * scale
        let bf = clamped.z * scale

        let r0 = min(Int(floor(rf)), dim - 1)
        let g0 = min(Int(floor(gf)), dim - 1)
        let b0 = min(Int(floor(bf)), dim - 1)
        let r1 = min(r0 + 1, dim - 1)
        let g1 = min(g0 + 1, dim - 1)
        let b1 = min(b0 + 1, dim - 1)

        let dr = rf - Float(r0)
        let dg = gf - Float(g0)
        let db = bf - Float(b0)

        func at(_ r: Int, _ g: Int, _ b: Int) -> SIMD3<Float> {
            let idx = ((b * dim + g) * dim + r) * 3
            return SIMD3<Float>(rgbTable[idx], rgbTable[idx + 1], rgbTable[idx + 2])
        }

        let c00 = simd_mix(at(r0, g0, b0), at(r1, g0, b0), SIMD3<Float>(repeating: dr))
        let c01 = simd_mix(at(r0, g1, b0), at(r1, g1, b0), SIMD3<Float>(repeating: dr))
        let c10 = simd_mix(at(r0, g0, b1), at(r1, g0, b1), SIMD3<Float>(repeating: dr))
        let c11 = simd_mix(at(r0, g1, b1), at(r1, g1, b1), SIMD3<Float>(repeating: dr))
        let c0 = simd_mix(c00, c01, SIMD3<Float>(repeating: dg))
        let c1 = simd_mix(c10, c11, SIMD3<Float>(repeating: dg))
        let sampled = simd_mix(c0, c1, SIMD3<Float>(repeating: db))

        // Intensidade 0%..200%: extrapolação diferencial limitada com proteção de gamut
        let k = min(max(intensity, 0.0), 2.0)
        let blended = rgb + (sampled - rgb) * k
        return simd_clamp(blended, SIMD3<Float>(repeating: 0.0), SIMD3<Float>(repeating: 1.0))
    }

    public func clearTextureCache() {
        lock.lock()
        cachedTextures.removeAll()
        lruKeys.removeAll()
        lock.unlock()
    }
}
