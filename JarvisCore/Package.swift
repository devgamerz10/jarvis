// swift-tools-version: 6.2

import PackageDescription

// Pure logic for Jarvis: no UI and no glasses SDK, so it can be tested anywhere.
let package = Package(
  name: "JarvisCore",
  platforms: [.iOS(.v26), .macOS(.v15)],
  products: [
    .library(name: "JarvisCore", targets: ["JarvisCore"])
  ],
  targets: [
    .target(name: "JarvisCore"),
    .testTarget(name: "JarvisCoreTests", dependencies: ["JarvisCore"]),
  ]
)
