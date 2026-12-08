// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CueVideo",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CueVideo", targets: ["CueVideo"]),
        // The MCP server Claude uses to control CueVideo (ships inside CueVideo.app).
        .executable(name: "cuevideo-mcp", targets: ["CueVideoMCP"]),
        // The PTZ camera engine, shared with CueScreens and CueStack.
        .library(name: "CueCameras", targets: ["CueCameras"]),
        // The engine's name while this package also drove an ATEM switcher. Churchfront Screens
        // and CueStack build against this product, so it stays as an alias for CueCameras.
        .library(name: "CueATEM", targets: ["CueATEM"]),
    ],
    dependencies: [
        // Churchfront Kit (formerly CueKit), shared with the other suite apps: the Signal design tokens and Figtree.
        .package(url: "https://github.com/Churchfront/churchfront-kit.git", from: "0.2.1"),
    ],
    targets: [
        .target(name: "CueCameras", path: "Sources/CueCameras"),
        // Compatibility alias: re-exports CueCameras so `import CueATEM` keeps working.
        .target(name: "CueATEM", dependencies: ["CueCameras"], path: "Sources/CueATEM"),
        // NDI in by loading the runtime at run time (no SDK needed to build).
        .target(name: "NDIBridge", path: "Sources/NDIBridge"),
        .executableTarget(name: "CueVideoMCP", path: "Sources/CueVideoMCP"),
        .executableTarget(
            name: "CueVideo",
            dependencies: ["CueCameras", "NDIBridge", .product(name: "CueDesign", package: "churchfront-kit")],
            path: "Sources/CueVideo"
        ),
        // Runs the camera code against pretend cameras on this Mac: swift test
        .testTarget(name: "CueCamerasTests", dependencies: ["CueCameras"], path: "Tests/CueCamerasTests"),
        .testTarget(name: "CueVideoTests", dependencies: ["CueVideo", "CueCameras"], path: "Tests/CueVideoTests"),
    ]
)
