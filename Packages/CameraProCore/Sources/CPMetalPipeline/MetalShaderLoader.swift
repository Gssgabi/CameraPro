import Foundation
import Metal

/// Carregador robusto de pipelines Metal: tenta primeiro a biblioteca pré-compilada (`default.metallib`)
/// do bundle principal e recorre à compilação direta dos arquivos `.metal` caso o ambiente seja um runner de testes isolado.
public final class MetalShaderLoader: @unchecked Sendable {
    public let device: MTLDevice
    private let lock = NSLock()
    private var libraries: [MTLLibrary] = []
    private var pipelines: [String: MTLComputePipelineState] = [:]

    public init(device: MTLDevice) {
        self.device = device
        loadAllAvailableLibraries()
    }

    private func loadAllAvailableLibraries() {
        var loaded: [MTLLibrary] = []
        if let mainLib = try? device.makeDefaultLibrary(bundle: Bundle.main) {
            loaded.append(mainLib)
        } else if let defLib = device.makeDefaultLibrary() {
            loaded.append(defLib)
        }

        // Fallback direto via fontes .metal no bundle do pacote para garantir 100% de execução em XCTest e Simulador
        let shaderNames = [
            "ColorSpaceAndLog",
            "ColorLab",
            "CinematographicEffects",
            "OffcutAndCreativeShaders",
            "MaskAndScopes",
            "RestorationAndStabilize",
        ]
        for name in shaderNames {
            let url = Bundle.module.url(forResource: name, withExtension: "metal", subdirectory: "Shaders")
                ?? Bundle.module.url(forResource: name, withExtension: "metal")
                ?? Bundle.main.url(forResource: name, withExtension: "metal")
            if let url, let src = try? String(contentsOf: url, encoding: .utf8) {
                let opts = MTLCompileOptions()
                if let lib = try? device.makeLibrary(source: src, options: opts) {
                    loaded.append(lib)
                }
            }
        }
        lock.lock()
        self.libraries = loaded
        lock.unlock()
    }

    public func computePipeline(named functionName: String) throws -> MTLComputePipelineState {
        lock.lock()
        if let cached = pipelines[functionName] {
            lock.unlock()
            return cached
        }
        let libs = libraries
        lock.unlock()

        for lib in libs {
            if let fn = lib.makeFunction(name: functionName) {
                let pso = try device.makeComputePipelineState(function: fn)
                lock.lock()
                pipelines[functionName] = pso
                lock.unlock()
                return pso
            }
        }
        throw NSError(
            domain: "com.camerapro.metal",
            code: 404,
            userInfo: [NSLocalizedDescriptionKey: "Função Metal não encontrada: \(functionName)"]
        )
    }
}
