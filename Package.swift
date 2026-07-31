// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Klarzeile",
    defaultLocalization: "de",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Klarzeile", targets: ["Klarzeile"])
    ],
    dependencies: [
        .package(
            url: "https://github.com/argmaxinc/argmax-oss-swift.git",
            from: "1.0.0"
        ),
        .package(
            url: "https://github.com/ml-explore/mlx-swift-lm.git",
            from: "3.31.4"
        ),
        .package(
            url: "https://github.com/huggingface/swift-huggingface.git",
            from: "0.9.0"
        ),
        .package(
            url: "https://github.com/huggingface/swift-transformers.git",
            from: "1.3.0"
        )
    ],
    targets: [
        .executableTarget(
            name: "Klarzeile",
            dependencies: [
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            path: "Sources/WhisperLocal",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "KlarzeileTests",
            dependencies: ["Klarzeile"],
            path: "Tests/WhisperLocalTests"
        )
    ]
)
