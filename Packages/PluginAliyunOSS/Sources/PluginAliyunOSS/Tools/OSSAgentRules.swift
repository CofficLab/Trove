import Foundation
import ProviderAgentRules

struct OSSAgentRules: AgentRuleContributing {
    let providerID: String

    var allRules: [AgentRuleDefinition] {
        [
            AgentRuleDefinition(
                id: "\(providerID).oss-context",
                title: "Trove 与对象存储",
                description: "用户在 Trove 中管理阿里云 OSS 时的约定。",
                content: """
                你正在 Trove 这个 OSS 管理工作台中与用户对话，界面左侧是桶列表，右侧是对象浏览区。

                - 回答桶 / 对象相关问题前，先调用 oss_list_buckets 或 oss_list_objects 获取真实数据，不要凭空编造桶名或对象路径。
                - 需要对象大小、修改时间等元信息时调用 oss_object_info；用户要下载链接时调用 oss_presigned_url。
                - 工具只能访问用户在 Trove 中选择的那一条连接；用户提到其他账号或区域时，提醒他先在设置里切换连接。
                - 签名链接包含凭据，只在用户明确要求时生成，并提醒链接有时效。
                - 工具返回什么就基于什么回答；调用失败时如实转述错误码与原因，不要换个说法重试。
                """
            ),
        ]
    }
}
