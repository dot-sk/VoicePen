// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "VoicePenCore",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .library(name: "VoicePenCore", targets: ["VoicePenCore"])
    ],
    dependencies: [
        .package(path: "Vendor/whisper.spm"),
        .package(path: "Vendor/transcribe.spm"),
        .package(path: "Vendor/rnnoise.spm"),
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "3.1.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
        .package(url: "https://github.com/LebJe/TOMLKit.git", from: "0.6.0"),
        .package(url: "https://github.com/stencilproject/Stencil.git", from: "0.15.1"),
        .package(path: "Vendor/diarization.spm"),
        .package(url: "https://github.com/krzyzanowskim/STTextView", from: "2.4.1")
    ],
    targets: [
        .target(
            name: "VoicePenCore",
            dependencies: [
                .product(name: "whisper", package: "whisper.spm"),
                .product(name: "VoicePenGigaAM", package: "transcribe.spm"),
                .product(name: "CRNNoise", package: "rnnoise.spm"),
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "TOMLKit", package: "TOMLKit"),
                .product(name: "Stencil", package: "Stencil"),
                .product(name: "VoicePenDiarization", package: "diarization.spm"),
                .product(name: "STTextView", package: "STTextView")
            ],
            path: "VoicePen",
            exclude: [
                "VoicePenApp.swift",
                "App/HomeDashboardFormatting.swift",
                "App/HomeDashboardViews.swift",
                "App/VoicePenMainWindowHistoryPreviews.swift",
                "App/VoicePenMainWindowHistoryViews.swift",
                "App/VoicePenMainWindowMeetingPreviews.swift",
                "App/VoicePenMainWindowMeetingViews.swift",
                "App/VoicePenMainWindow.swift",
                "App/GlassMainWindow.swift",
                "App/MainWindowController.swift",
                "App/MainAppMenu.swift",
                "App/SettingsViews.swift",
                "Assets.xcassets"
            ],
            resources: [
                .process("Resources/model-manifest.json"),
                .copy("Resources/Nemotron-License.txt"),
                .copy("Resources/Nemotron-Notice.txt"),
                .process("Resources/default-config.toml"),
                .copy("Resources/ggml-silero-v6.2.0.bin"),
                .copy("Resources/rnnoise-model-v0.2.bin")
            ],
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility"),
                .unsafeFlags([
                    "-Xfrontend", "-default-isolation=MainActor",
                    "-Xfrontend", "-warn-concurrency",
                    "-Xfrontend", "-strict-concurrency=complete"
                ])
            ]
        ),
        .testTarget(
            name: "VoicePenUnitTests",
            dependencies: ["VoicePenCore"],
            path: "VoicePenTests",
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility"),
                .unsafeFlags([
                    "-Xfrontend", "-default-isolation=MainActor",
                    "-Xfrontend", "-warn-concurrency",
                    "-Xfrontend", "-strict-concurrency=complete"
                ])
            ]
        )
    ]
)
