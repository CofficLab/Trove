import Foundation
import ProviderPromptSuggestion

/// Trove 聊天空态里的示例提示。
///
/// 点击后直接发送到当前会话（没有会话时自动新建）。提示只描述意图，
/// 真实数据由 `oss_list_buckets` / `oss_list_objects` 等工具获取。
@MainActor
enum TroveChatSuggestions {

    static func register(on provider: any PromptSuggestionProviding) {
        for suggestion in all {
            provider.register(suggestion)
        }
    }

    private static var all: [PromptSuggestion] {
        [
            PromptSuggestion(
                id: "com.coffic.trove.suggestion.overview",
                title: "桶里都有什么？",
                prompt: "列出当前连接下所有存储桶，并说明每个桶的创建时间和存储类型。",
                order: 10,
                systemImage: "shippingbox"
            ),
            PromptSuggestion(
                id: "com.coffic.trove.suggestion.folder",
                title: "看看这个目录",
                prompt: "列出当前界面所在目录下的对象，按文件夹和文件分组，并给出总大小。",
                order: 20,
                systemImage: "folder"
            ),
            PromptSuggestion(
                id: "com.coffic.trove.suggestion.link",
                title: "给我下载链接",
                prompt: "为我提到的对象生成一个带过期时间的签名下载链接，并说明有效期。",
                order: 30,
                systemImage: "link"
            ),
            PromptSuggestion(
                id: "com.coffic.trove.suggestion.big",
                title: "哪些对象最大？",
                prompt: "扫描当前存储桶（最多 1000 个对象），找出体积最大的 10 个对象，并说明各自的位置和存储类型。",
                order: 40,
                systemImage: "internaldrive"
            ),
        ]
    }
}
