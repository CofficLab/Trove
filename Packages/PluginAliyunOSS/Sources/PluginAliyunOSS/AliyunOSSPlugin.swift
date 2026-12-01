import KernelCore
import KitAgentTool
import ProviderActivityBar
import ProviderAgentRules
import ProviderContentView
import ProviderRootView
import ProviderSettingView
import ProviderStorage
import ProviderToolManager
import SwiftUI

/// 阿里云 OSS 工作台插件：ActivityBar 入口 + 桶/对象浏览 + 设置入口 + Agent 工具。
@MainActor
public final class AliyunOSSPlugin: SuperPlugin {
    public let id = "com.coffic.trove.plugin.oss"
    public let order = 100

    public var metadata: PluginMetadata {
        PluginMetadata(
            id: id,
            name: "Aliyun OSS",
            description: "Browse and manage Alibaba Cloud OSS buckets and objects.",
            version: "0.1.0",
            category: .general,
            stage: .stable,
            policy: .alwaysOn
        )
    }

    public static let activityBarItemID = "com.coffic.trove.plugin.oss.entry"
    public static let settingsEntryID = "com.coffic.trove.plugin.oss.settings"
    public static let keychainService = "com.coffic.trove.plugin.oss.credentials"

    private static let toolNames = [
        "oss_list_buckets",
        "oss_list_objects",
        "oss_object_info",
        "oss_presigned_url",
    ]

    private var model: TroveWorkspaceModel?
    private weak var activityBar: (any ActivityBarProviding)?

    public init() {}

    public func onBoot(kernel: KernelCoreContainer) throws {
        guard let storage = kernel.resolveProvider((any StorageProviding).self) else { return }
        let model = TroveWorkspaceModel(
            dataDirectory: storage.pluginDataDirectory(for: id),
            keychainService: Self.keychainService
        )
        self.model = model

        kernel.resolveProvider((any SettingViewProviding).self)?.addEntries([
            SettingEntryItem(
                id: Self.settingsEntryID,
                title: TroveL10n.t("trove.settings.title"),
                systemImage: "cloud",
                order: 300
            ) {
                TroveSettingsView(model: model)
            },
        ])

        let activityBar = kernel.resolveProvider((any ActivityBarProviding).self)
        self.activityBar = activityBar
        activityBar?.addItems([
            ActivityBarItem(
                id: Self.activityBarItemID,
                title: TroveL10n.t("trove.title"),
                systemImage: "cloud",
                order: order,
                ownerPluginID: id
            ) { [weak self] state in
                guard let self else { return }
                switch state {
                case .activated:
                    self.activate(kernel: kernel)
                case .deactivated:
                    self.deactivate(kernel: kernel)
                }
            },
        ])

        registerAgentCapabilities(kernel: kernel, model: model)
    }

    public func onReady(kernel: KernelCoreContainer) throws {
        activityBar?.activateItem(id: Self.activityBarItemID)
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        kernel.resolveProvider((any ActivityBarProviding).self)?
            .removeItems(ids: [Self.activityBarItemID])
        kernel.resolveProvider((any SettingViewProviding).self)?
            .removeEntries(ids: [Self.settingsEntryID])
        let toolManager = kernel.resolveProvider((any ToolManagerProviding).self)
        for name in Self.toolNames {
            toolManager?.remove(id: name)
        }
        kernel.resolveProvider((any AgentRuleProviding).self)?
            .removeProvider(providerID: id)
        kernel.resolveProvider((any ContentViewProviding).self)?.setContentView(nil)
        kernel.resolveProvider((any RootViewProviding).self)?.setContentHeaderViewHidden(false)
        model = nil
    }

    // MARK: - Agent capabilities

    private func registerAgentCapabilities(kernel: KernelCoreContainer, model: TroveWorkspaceModel) {
        let access = model.accessBox
        if let toolManager = kernel.resolveProvider((any ToolManagerProviding).self) {
            let tools: [any SuperAgentTool] = [
                OSSListBucketsTool(access: access),
                OSSListObjectsTool(access: access),
                OSSObjectInfoTool(access: access),
                OSSPresignedURLTool(access: access),
            ]
            for tool in tools {
                toolManager.add(tool, pluginID: id)
            }
        }
        kernel.resolveProvider((any AgentRuleProviding).self)?
            .addProvider(OSSAgentRules(providerID: id))
    }

    // MARK: - Activation

    private func activate(kernel: KernelCoreContainer) {
        guard let model else { return }
        kernel.resolveProvider((any ContentViewProviding).self)?
            .setContentView(AnyView(TroveWorkspaceView(model: model)))
        kernel.resolveProvider((any RootViewProviding).self)?.setContentHeaderViewHidden(true)
    }

    private func deactivate(kernel: KernelCoreContainer) {
        kernel.resolveProvider((any ContentViewProviding).self)?.setContentView(nil)
        kernel.resolveProvider((any RootViewProviding).self)?.setContentHeaderViewHidden(false)
    }
}
