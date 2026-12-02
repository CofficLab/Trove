import AppKit
import KernelCore
import LumiFactory
import SwiftUI

/// 应用入口：装配流水线、窗口壳、设置深链全部由 LumiFactory 解释
/// `TroveHostManifest` 执行；本文件只负责把启动器接到 SwiftUI 入口。
@main
struct TroveApp: App {
    // delegate adaptor 必须挂在 @main 根 App 上：SwiftUI 只为根 App 安装
    // NSApplicationDelegateAdaptor，放在嵌套结构上不会生效。
    @NSApplicationDelegateAdaptor private var appDelegate: HostAppDelegate

    init() {
        // 禁用窗口状态恢复必须在根 App.init 写入（恢复发生在 delegate 回调之前）。
        HostAppDelegate.prepareForLaunch()
        appDelegate.bootstrapper = TroveAssembly.bootstrapper
    }

    var body: some Scene {
        // 单例主窗口：与 Lode / Wharf 一致，避免 WindowGroup 拓扑下重复建窗。
        HostMacScenes(bootstrapper: TroveAssembly.bootstrapper).body
    }
}

/// 宿主级装配单例：App.init 可能被 SwiftUI 多次求值，启动器必须经单例创建，
/// 保证视图持有的与注入 AppDelegate 的是同一个实例。
@MainActor
enum TroveAssembly {
    static let updates = UpdateController()
    static let bootstrapper = KernelBootstrapper(
        manifest: TroveHostManifest.make {
            TroveAssembly.updates.checkForUpdates()
        }
    )
}
