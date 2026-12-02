import KernelCore
import LumiFactory
import PluginAbout
import PluginAliyunOSS
import PluginChatEmptyState
import PluginChatFileAttachment
import PluginChatScreenshot
import PluginConversationBehavior
import PluginConversationCacheHitRate
import PluginConversationElapsedTime
import PluginConversationExport
import PluginConversationFork
import PluginConversationInput
import PluginConversationList
import PluginConversationMode
import PluginConversationNew
import PluginConversationSpeed
import PluginConversationState
import PluginConversationStats
import PluginConversationTitle
import PluginConversationTokenUsage
import PluginConversationVerbosity
import PluginLLMContext
import PluginLLMProviderAiRouter
import PluginLLMProviderAliyun
import PluginLLMProviderAnthropic
import PluginLLMProviderCommandCode
import PluginLLMProviderDeepSeek
import PluginLLMProviderFeifeimiao
import PluginLLMProviderFlyMux
import PluginLLMProviderHappyCode
import PluginLLMProviderHyperAPI
import PluginLLMProviderKimiCode
import PluginLLMProviderLPgpt
import PluginLLMProviderMegaLLM
import PluginLLMProviderMiniMax
import PluginLLMProviderOpenAI
import PluginLLMProviderOpenCode
import PluginLLMProviderOpenRouter
import PluginLLMProviderStepFun
import PluginLLMProviderSublyx
import PluginLLMProviderTencent
import PluginLLMProviderXiaomi
import PluginLLMProviderXybbz
import PluginLLMProviderZhipu
import PluginLLMProviderSettings
import PluginMessageListStandard
import PluginMessageRenderer
import PluginMessageSender
import PluginModelSelector
import PluginSettingGeneral
import PluginSettingView
import PluginSkill
import PluginThemeManager
import PluginThemePack
import PluginToolActivity
import ProviderExternalFile
import ProviderRootView
import ProviderUninstall
import SwiftUI
import WorkbenchRootView

/// Trove 的宿主清单：与共享装配引擎（LumiFactory）之间的全部差异。
///
/// 装配流水线（基线 Provider → 迁移 → 启动 → 接线）、窗口壳、设置深链、
/// 外部文件打开排队全部由 `KernelAssembler` / `HostAppDelegate` 统一解释；
/// 这里只声明品牌身份、插件目录、存储/主题配置与三个钩子：
/// - `registerProviders`：基线未覆盖的 App 域 Provider（OSS 工具链依赖的
///   对话 / LLM / 工具管理 / Rail / 外部文件等）；
/// - `wireKernel`：共享接线未覆盖的 Rail / 对话尾栏视图挂载与对话绑定；
/// - `makeMainView`：标准根视图组装。
@MainActor
enum TroveHostManifest {

    static func make(
        checkForUpdates: (@MainActor @Sendable () -> Void)? = nil
    ) -> HostManifest {
        HostManifest(
            identity: HostIdentity(
                appName: "Trove",
                loggerSubsystem: "com.coffic.trove",
                mainWindowID: "trove.main",
                settingsWindowID: "trove.settings",
                accessibilityPrefix: "trove",
                mainWindowDefaultSize: CGSize(width: 1100, height: 760),
                settingsWindowDefaultSize: CGSize(width: 960, height: 600)
            ),
            makePlugins: { makePlugins() },
            storage: HostStorageConfiguration(
                stateStorePluginID: "com.coffic.lumi.plugin.plugin-manager",
                dataRootDirectoryOverride: { uiTestDataRoot() },
                legacyDirectoryMigrations: [
                    "com.coffic.lumi.plugin.plugin-manager": ["PluginManager"],
                    "com.coffic.lumi.plugin.tool-manager": ["ToolManager"],
                ]
            ),
            theme: HostThemeConfiguration(storageDirectoryName: "ThemeManager"),
            // 根视图是 host provider：Workbench 布局（ActivityBar + 内容区 + 尾栏）
            // 由共享 WorkbenchRootView 提供。
            makeRootViewProvider: {
                WorkbenchRootViewProviding(loggerSubsystem: "com.coffic.trove")
            },
            registerProviders: { kernel in
                try TroveProviderAssembly.register(kernel: kernel)
            },
            wireKernel: { kernel in
                TroveProviderAssembly.wire(kernel: kernel)
            },
            makeMainView: { kernel in
                kernel.resolveProvider((any RootViewProviding).self)?.makeRootView()
                    ?? AnyView(EmptyView())
            },
            features: HostFeatures(
                openExternalPath: { kernel, url in
                    _ = kernel.resolveProvider((any ExternalFileOpening).self)?.open(url)
                },
                checkForUpdates: checkForUpdates,
                // AX 契约（与 Lode / Wharf 一致）：内容级 id 会被 SwiftUI 传播
                // 遮蔽后代标识，关闭内容标识、改用 1×1 就绪标记 overlay。
                appliesWindowContentIdentifiers: false,
                usesReadyMarkerOverlays: true
            )
        )
    }

    // MARK: - Plugin Assembly

    /// 聊天能力由 LumiChat 同源插件提供。OSS 工作台是 Trove 的主业务入口，
    /// 插件自身声明 alwaysOn，始终启动。
    static func makePlugins() -> [any SuperPlugin] {
        [
            // 设置-通用：共享远程包不为 Trove 预设品牌，配置在此内联。
            SettingGeneralPlugin(
                configuration: SettingGeneralConfiguration(
                    pluginID: "com.coffic.trove.plugin.setting-general",
                    loggerSubsystem: "com.coffic.trove.plugin.setting-general",
                    applicationName: "Trove",
                    description: "Registers the General settings entry with app info, manuals and uninstall.",
                    openSettingsNotificationName: "lumi.openSettings",
                    uninstallBranding: UninstallBranding(
                        applicationName: "Trove",
                        willUninstallNotificationName: "com.coffic.trove.uninstall.will-uninstall",
                        confirmationPhrase: "删除 Trove 数据",
                        applicationDataDisplayName: "Trove 数据",
                        applicationDisplayName: "Trove 应用",
                        whitelistDescriptionName: "Trove",
                        bundleIdentifierPrefix: "com.coffic.trove",
                        legacyBundleIdentifier: "com.coffic.Trove",
                        appGroupIdentifiers: [],
                        debugAppGroupIdentifiers: [],
                        legacyApplicationSupportDirectories: ["Trove"],
                        keychainServices: [
                            "com.coffic.trove.apikey",
                            "com.coffic.trove.plugin.oss.credentials",
                        ],
                        debugKeychainServices: []
                    ),
                    showsUpdateChannelSection: false,
                    showsCLIInstallSection: false,
                    alwaysShowManualsSection: false,
                    showsDiagnosticsSection: false,
                    registersOpenSettingsCommand: false
                )
            ),
            PluginSettingView(id: "com.coffic.lumi.plugin.setting-view"),
            // 主题管理：ThemeManagerPlugin 负责 ThemeProviding 的创建与持久化，
            // ThemePackPlugin 注册内置主题并贡献「外观」设置入口与主题菜单。
            ThemeManagerPlugin(id: "com.coffic.lumi.plugin.theme-manager"),
            ThemePackPlugin(id: "com.coffic.lumi.plugin.theme-pack"),
            MessageSenderPlugin(),
            ConversationStatePlugin(),
            MessageRendererPlugin(),
            AiRouterProviderPlugin(),
            AliyunProviderPlugin(),
            AnthropicProviderPlugin(),
            DeepSeekProviderPlugin(),
            FeifeimiaoProviderPlugin(),
            FlyMuxProviderPlugin(),
            HappyCodeProviderPlugin(),
            HyperAPIProviderPlugin(),
            KimiCodeProviderPlugin(),
            LPgptProviderPlugin(),
            MegaLLMProviderPlugin(),
            MiniMaxProviderPlugin(),
            OpenAIProviderPlugin(),
            OpenCodeProviderPlugin(),
            CommandCodeProviderPlugin(),
            OpenRouterProviderPlugin(),
            StepFunProviderPlugin(),
            SublyxProviderPlugin(),
            TencentProviderPlugin(),
            XiaomiProviderPlugin(),
            XybbzProviderPlugin(),
            ZhipuProviderPlugin(),
            PluginMessageListStandardPlugin(),
            ChatEmptyStatePlugin(),
            ModelSelectorPlugin(),
            ConversationInputPlugin(),
            ConversationListPlugin(),
            ConversationNewPlugin(),
            // 聊天窗顶栏 / 工具栏 / 操作栏的内容全部由插件贡献；
            // 少了这些插件时 ChatSection 会渲染出空的 chrome 条。
            LLMContextPlugin(),
            ToolActivityPlugin(),
            ConversationTitlePlugin(),
            ConversationAgentTurnCountPlugin(),
            ConversationTokenUsagePlugin(),
            ConversationSpeedPlugin(),
            ConversationElapsedTimePlugin(),
            ConversationCacheHitRatePlugin(),
            ConversationModePlugin(),
            ConversationVerbosityPlugin(),
            ConversationLanguagePlugin(),
            ConversationReasoningPlugin(),
            ChatFileAttachmentPlugin(),
            ChatScreenshotPlugin(),
            ConversationExportPlugin(),
            ConversationForkPlugin(),
            SkillPlugin(),
            LLMProviderSettingsPlugin(),
            // 关于：共享远程包 LumiPluginAbout，注入 Trove 品牌配置。
            AboutPlugin(
                id: "com.coffic.trove.plugin.about",
                configuration: AboutConfiguration(
                    officialWebsiteURLString: "https://coffic.cn/trove",
                    privacyPolicyURLString: "https://coffic.cn/privacy",
                    termsOfServiceURLString: "https://coffic.cn/terms"
                )
            ),
            // OSS 工作台是 Trove 的主业务入口，始终启动。
            AliyunOSSPlugin(),
        ]
    }

    // MARK: - UI Test Isolation

    private static func uiTestDataRoot() -> URL? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["TROVE_UI_TEST_DATA_ROOT"]
            .flatMap { path in
                path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
            }
        #else
        return nil
        #endif
    }
}
