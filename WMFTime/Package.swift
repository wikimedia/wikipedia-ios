// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "WMFTime",
    // macOS is listed so that `swift test` can run the tests on the build machine, without a simulator.
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(
            name: "WMFTime",
            targets: ["WMFTime"])
    ],
    targets: [
        .target(
            name: "WMFTime"),
        .testTarget(
            name: "WMFTimeTests",
            dependencies: ["WMFTime"]
        )
    ],
    swiftLanguageModes: [.v6]
)
