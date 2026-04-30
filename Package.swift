// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NativeAudioTranslator",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "NativeAudioTranslatorCore",
            targets: ["NativeAudioTranslatorCore"]
        ),
        .executable(
            name: "NativeAudioTranslatorApp",
            targets: ["NativeAudioTranslatorApp"]
        ),
        .executable(
            name: "NativeAudioTranslatorDiagnostics",
            targets: ["NativeAudioTranslatorDiagnostics"]
        )
    ],
    targets: [
        .target(
            name: "NativeAudioTranslatorCore"
        ),
        .executableTarget(
            name: "NativeAudioTranslatorApp",
            dependencies: ["NativeAudioTranslatorCore"]
        ),
        .executableTarget(
            name: "NativeAudioTranslatorDiagnostics",
            dependencies: ["NativeAudioTranslatorCore"]
        ),
        .executableTarget(
            name: "NativeAudioTranslatorValidation",
            dependencies: ["NativeAudioTranslatorCore"]
        )
    ]
)
