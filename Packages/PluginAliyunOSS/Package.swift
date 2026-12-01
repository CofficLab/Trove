// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PluginAliyunOSS",
    defaultLocalization: "en",
    platforms: [.macOS("14.0")],
    products: [
        .library(name: "PluginAliyunOSS", targets: ["PluginAliyunOSS"]),
    ],
    dependencies: [
        .package(url: "https://github.com/lumi-softworks/LumiKernel.git", from: "1.1.3"),
        .package(url: "https://github.com/lumi-softworks/LumiProviders.git", from: "1.28.4"),
        .package(url: "https://github.com/lumi-softworks/LumiSettings.git", from: "1.1.3"),
        .package(url: "https://github.com/lumi-softworks/LumiUI.git", from: "1.19.4"),
        .package(url: "https://github.com/lumi-softworks/LumiKitAgentTool.git", from: "1.0.7"),
        .package(url: "https://github.com/lumi-softworks/LumiProviderToolManager.git", from: "1.0.5"),
    ],
    targets: [
        .target(
            name: "PluginAliyunOSS",
            dependencies: [
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "LumiUI", package: "LumiUI"),
                .product(name: "ProviderActivityBar", package: "LumiProviders"),
                .product(name: "ProviderAgentRules", package: "LumiProviders"),
                .product(name: "ProviderContentView", package: "LumiProviders"),
                .product(name: "ProviderRootView", package: "LumiProviders"),
                .product(name: "ProviderStorage", package: "LumiProviders"),
                .product(name: "ProviderToast", package: "LumiProviders"),
                .product(name: "ProviderSettingView", package: "LumiSettings"),
                .product(name: "KitAgentTool", package: "LumiKitAgentTool"),
                .product(name: "ProviderToolManager", package: "LumiProviderToolManager"),
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "PluginAliyunOSSTests",
            dependencies: ["PluginAliyunOSS"]
        ),
    ]
)
