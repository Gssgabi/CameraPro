// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CameraProCore",
    defaultLocalization: "pt-BR",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "CPRNNoiseC", targets: ["CPRNNoiseC"]),
        .library(name: "CPCoreModels", targets: ["CPCoreModels"]),
        .library(name: "CPColorManagement", targets: ["CPColorManagement"]),
        .library(name: "CPLUTEngine", targets: ["CPLUTEngine"]),
        .library(name: "CPMetalPipeline", targets: ["CPMetalPipeline"]),
        .library(name: "CPMaskEngine", targets: ["CPMaskEngine"]),
        .library(name: "CPAutoMode", targets: ["CPAutoMode"]),
        .library(name: "CPStabilizeAndRestore", targets: ["CPStabilizeAndRestore"]),
        .library(name: "CPAudioAndAI", targets: ["CPAudioAndAI"]),
        .library(name: "CPCameraCapture", targets: ["CPCameraCapture"]),
        .library(name: "CPEditor", targets: ["CPEditor"]),
        .library(name: "CPStreamingAndRemote", targets: ["CPStreamingAndRemote"]),
        .library(name: "CPDesignSystem", targets: ["CPDesignSystem"]),
    ],
    targets: [
        .target(
            name: "CPRNNoiseC",
            path: "Sources/CPRNNoiseC",
            publicHeadersPath: "include",
            cSettings: [
                .define("RNNOISE_BUILD", to: "1"),
                .define("CPU_INFO_BY_C", to: "1"),
                .define("USE_WEIGHTS_FILE", to: "1"),
                .headerSearchPath("."),
                .unsafeFlags(["-w"])
            ]
        ),
        .target(
            name: "CPCoreModels",
            path: "Sources/CPCoreModels"
        ),
        .target(
            name: "CPColorManagement",
            dependencies: ["CPCoreModels"],
            path: "Sources/CPColorManagement"
        ),
        .target(
            name: "CPLUTEngine",
            dependencies: ["CPCoreModels", "CPColorManagement"],
            path: "Sources/CPLUTEngine"
        ),
        .target(
            name: "CPMetalPipeline",
            dependencies: ["CPCoreModels", "CPColorManagement", "CPLUTEngine"],
            path: "Sources/CPMetalPipeline",
            resources: [
                .copy("Shaders")
            ]
        ),
        .target(
            name: "CPMaskEngine",
            dependencies: ["CPCoreModels", "CPMetalPipeline"],
            path: "Sources/CPMaskEngine"
        ),
        .target(
            name: "CPAutoMode",
            dependencies: ["CPCoreModels", "CPColorManagement", "CPLUTEngine", "CPMetalPipeline", "CPMaskEngine"],
            path: "Sources/CPAutoMode"
        ),
        .target(
            name: "CPStabilizeAndRestore",
            dependencies: ["CPCoreModels", "CPMetalPipeline", "CPMaskEngine"],
            path: "Sources/CPStabilizeAndRestore"
        ),
        .target(
            name: "CPAudioAndAI",
            dependencies: ["CPRNNoiseC", "CPCoreModels"],
            path: "Sources/CPAudioAndAI",
            resources: [
                .copy("Resources/rnnoise_weights.bin")
            ]
        ),
        .target(
            name: "CPCameraCapture",
            dependencies: [
                "CPCoreModels", "CPColorManagement", "CPLUTEngine",
                "CPMetalPipeline", "CPMaskEngine", "CPAutoMode",
                "CPStabilizeAndRestore", "CPAudioAndAI"
            ],
            path: "Sources/CPCameraCapture"
        ),
        .target(
            name: "CPEditor",
            dependencies: [
                "CPCoreModels", "CPColorManagement", "CPLUTEngine",
                "CPMetalPipeline", "CPMaskEngine", "CPAutoMode",
                "CPStabilizeAndRestore", "CPAudioAndAI"
            ],
            path: "Sources/CPEditor"
        ),
        .target(
            name: "CPStreamingAndRemote",
            dependencies: ["CPCoreModels", "CPCameraCapture", "CPMetalPipeline", "CPAudioAndAI"],
            path: "Sources/CPStreamingAndRemote"
        ),
        .target(
            name: "CPDesignSystem",
            dependencies: ["CPCoreModels"],
            path: "Sources/CPDesignSystem"
        ),
    ]
)
