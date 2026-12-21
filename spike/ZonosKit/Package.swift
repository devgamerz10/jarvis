// swift-tools-version: 6.2
// Throwaway: xocialize/mlx-zonos3-tts-swift @ 05e9815 (MIT), only its Zonos3Core part,
// with iOS added, to see whether the Arjun voice runs on the iPhone.
import PackageDescription

let package = Package(
  name: "ZonosKit",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [.library(name: "Zonos3Core", targets: ["Zonos3Core"])],
  dependencies: [.package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.32.3")],
  targets: [
    .target(
      name: "Zonos3Core",
      dependencies: [
        .product(name: "MLX", package: "mlx-swift"),
        .product(name: "MLXNN", package: "mlx-swift"),
        .product(name: "MLXFast", package: "mlx-swift"),
        .product(name: "MLXRandom", package: "mlx-swift"),
        .product(name: "MLXFFT", package: "mlx-swift"),
      ],
      swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
