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
        )
    ],
    targets: [
        .target(
            name: "NativeAudioTranslatorCore"
        ),
        .executableTarget(
            name: "NativeAudioTranslatorValidation",
            dependencies: ["NativeAudioTranslatorCore"]
        )
    ]
)
