// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "VazheCore", platforms: [.macOS(.v13), .iOS(.v17)],
                      targets: [.target(name: "VazheCore", path: "Core"),
                                .testTarget(name: "CoreTests", dependencies: ["VazheCore"], path: "Tests")])
