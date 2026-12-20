// swift-tools-version:5.10
import PackageDescription

// 기능별 모듈: 각 기능은 독립 라이브러리 타깃이며 IsletCore 에만 의존한다.
let featureModules = ["Launcher", "InputSource", "Window", "AppSwitcher", "Uninstaller", "KeepAwake", "Island", "KeyboardClean", "Clipboard", "AppVolume", "Snippets", "ColorPicker", "Microphone", "Display", "Search"]

let package = Package(
    name: "Islet",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Islet", targets: ["Islet"]),
    ],
    dependencies: [
        // 자동 업데이트 (GitHub 릴리스 + appcast). docs/RELEASING.md 참고.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "IsletCore"),
        .target(name: "VirtualDisplayBridge", cSettings: [.unsafeFlags(["-fobjc-arc"])], linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("Foundation")]),
    ] + featureModules.map { name in
        .target(name: name, dependencies: name == "Display" ? ["IsletCore", "VirtualDisplayBridge"] : ["IsletCore"])
    } + [
        .executableTarget(
            name: "Islet",
            dependencies: ["IsletCore", .product(name: "Sparkle", package: "Sparkle")] + featureModules.map { .byName(name: $0) }
        ),
        .testTarget(
            name: "IsletTests",
            dependencies: ["IsletCore", "Launcher", "InputSource", "KeepAwake", "Window", "AppSwitcher", "Uninstaller", "KeyboardClean", "Island", "Clipboard", "AppVolume", "Snippets", "ColorPicker", "Microphone", "Display", "Search"]
        ),
    ]
)
