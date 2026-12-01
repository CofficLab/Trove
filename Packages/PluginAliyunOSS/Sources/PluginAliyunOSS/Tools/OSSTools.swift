import Foundation
import KitAgentTool

/// 让模型直接查询当前 OSS 连接的只读工具。
///
/// 所有工具通过 `OSSAccessBox` 取 UI 当前选中的连接，与界面看到的数据一致。
public struct OSSListBucketsTool: SuperAgentTool {
    let access: OSSAccessBox

    public init(access: OSSAccessBox) {
        self.access = access
    }

    public var name: String { "oss_list_buckets" }

    public func description(for language: LanguagePreference) -> String {
        if language == .chinese {
            return "列出当前 OSS 连接下可见的全部存储桶（名称、创建时间、存储类型）。回答桶相关问题前先调用。"
        }
        return "List all buckets visible to the current OSS connection (name, creation date, storage class). Call this before answering bucket questions."
    }

    public func inputSchema(for language: LanguagePreference) -> [String: Any] {
        ["type": "object", "properties": [:], "required": []]
    }

    public func displayDescription(for arguments: [String: ToolArgument]) -> String {
        "查看 OSS 存储桶列表"
    }

    public func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }

    public var executionCapability: ToolExecutionCapability { .parallelReadOnly }

    public func execute(arguments: [String: ToolArgument]) async throws -> String {
        let client = try await MainActor.run { try access.requireClient() }
        let buckets = try await client.listBuckets()
        guard !buckets.isEmpty else { return "No buckets." }
        return buckets
            .map { bucket in
                let date = bucket.creationDate.map { ISO8601DateFormatter().string(from: $0) } ?? "-"
                return "\(bucket.name)\t\(date)\t\(bucket.storageClass ?? "-")"
            }
            .joined(separator: "\n")
    }
}

public struct OSSListObjectsTool: SuperAgentTool {
    let access: OSSAccessBox

    public init(access: OSSAccessBox) {
        self.access = access
    }

    public var name: String { "oss_list_objects" }

    public func description(for language: LanguagePreference) -> String {
        if language == .chinese {
            return """
            列出某个桶（或某个前缀目录）下的对象。返回类型为 folder 的行表示子目录。
            参数：
            - bucket：桶名（必填）
            - prefix：目录前缀，例如 "images/2024/"（可选）
            - max_keys：返回条数，默认 100，最大 1000（可选）
            """
        }
        return """
        List objects under a bucket or prefix. Rows typed "folder" are virtual directories.
        Parameters:
        - bucket: bucket name (required)
        - prefix: folder prefix such as "images/2024/" (optional)
        - max_keys: number of keys, default 100, max 1000 (optional)
        """
    }

    public func inputSchema(for language: LanguagePreference) -> [String: Any] {
        [
            "type": "object",
            "properties": [
                "bucket": ["type": "string", "description": language == .chinese ? "桶名" : "Bucket name"],
                "prefix": ["type": "string", "description": language == .chinese ? "目录前缀" : "Folder prefix"],
                "max_keys": ["type": "integer", "description": language == .chinese ? "返回条数（默认 100）" : "Max keys (default 100)"],
            ],
            "required": ["bucket"],
        ]
    }

    public func displayDescription(for arguments: [String: ToolArgument]) -> String {
        let bucket = string(arguments, "bucket") ?? "?"
        let prefix = string(arguments, "prefix") ?? ""
        return "列出 \(bucket)/\(prefix) 下的对象"
    }

    public func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }

    public var executionCapability: ToolExecutionCapability { .parallelReadOnly }

    public func execute(arguments: [String: ToolArgument]) async throws -> String {
        guard let bucket = string(arguments, "bucket"), !bucket.isEmpty else {
            throw ToolExecutionError.executionFailed(toolName: name, reason: "Missing bucket")
        }
        let prefix = string(arguments, "prefix") ?? ""
        let maxKeys = min(max(ToolArgumentNumber.int(arguments["max_keys"]?.value) ?? 100, 1), 1000)

        let client = try await MainActor.run { try access.requireClient() }
        let page = try await client.listObjects(bucket: bucket, prefix: prefix, maxKeys: maxKeys)
        guard !page.entries.isEmpty else { return "No objects." }

        var lines = page.entries.map { entry in
            switch entry.kind {
            case .folder:
                return "folder\t\(entry.key)"
            case .object:
                let modified = entry.lastModified.map { ISO8601DateFormatter().string(from: $0) } ?? "-"
                return "object\t\(entry.key)\t\(entry.size)\t\(modified)"
            }
        }
        if page.isTruncated {
            lines.append("(truncated; narrow the prefix or raise max_keys)")
        }
        return lines.joined(separator: "\n")
    }

    private func string(_ arguments: [String: ToolArgument], _ key: String) -> String? {
        (arguments[key]?.value as? String)?.trimmingCharacters(in: .whitespaces)
    }
}

public struct OSSObjectInfoTool: SuperAgentTool {
    let access: OSSAccessBox

    public init(access: OSSAccessBox) {
        self.access = access
    }

    public var name: String { "oss_object_info" }

    public func description(for language: LanguagePreference) -> String {
        if language == .chinese {
            return "读取对象元信息（大小、修改时间、Content-Type、ETag、存储类型）。参数：bucket、key。"
        }
        return "Read object metadata (size, last modified, content type, ETag, storage class). Parameters: bucket, key."
    }

    public func inputSchema(for language: LanguagePreference) -> [String: Any] {
        [
            "type": "object",
            "properties": [
                "bucket": ["type": "string"],
                "key": ["type": "string"],
            ],
            "required": ["bucket", "key"],
        ]
    }

    public func displayDescription(for arguments: [String: ToolArgument]) -> String {
        let key = (arguments["key"]?.value as? String) ?? "?"
        return "查看对象信息 \(key)"
    }

    public func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }

    public var executionCapability: ToolExecutionCapability { .parallelReadOnly }

    public func execute(arguments: [String: ToolArgument]) async throws -> String {
        guard let bucket = (arguments["bucket"]?.value as? String), !bucket.isEmpty,
              let key = (arguments["key"]?.value as? String), !key.isEmpty
        else {
            throw ToolExecutionError.executionFailed(toolName: name, reason: "Missing bucket or key")
        }
        let client = try await MainActor.run { try access.requireClient() }
        guard let head = try await client.headObject(bucket: bucket, key: key) else {
            return "Object not found: \(bucket)/\(key)"
        }
        let modified = head.lastModified.map { ISO8601DateFormatter().string(from: $0) } ?? "-"
        return [
            "key: \(head.key)",
            "size: \(head.size)",
            "last_modified: \(modified)",
            "content_type: \(head.contentType ?? "-")",
            "etag: \(head.etag ?? "-")",
            "storage_class: \(head.storageClass ?? "-")",
        ].joined(separator: "\n")
    }
}

public struct OSSPresignedURLTool: SuperAgentTool {
    let access: OSSAccessBox

    public init(access: OSSAccessBox) {
        self.access = access
    }

    public var name: String { "oss_presigned_url" }

    public func description(for language: LanguagePreference) -> String {
        if language == .chinese {
            return """
            为对象生成带过期时间的签名下载链接（默认 1 小时）。
            参数：bucket、key、expires_in（秒，可选，最长 7 天）。
            链接包含访问凭据的签名，只发给用户本人，不要外传。
            """
        }
        return """
        Generate a signed download URL for an object (default 1 hour).
        Parameters: bucket, key, expires_in (seconds, optional, max 7 days).
        The link embeds credentials — share it only with the user.
        """
    }

    public func inputSchema(for language: LanguagePreference) -> [String: Any] {
        [
            "type": "object",
            "properties": [
                "bucket": ["type": "string"],
                "key": ["type": "string"],
                "expires_in": ["type": "integer", "description": language == .chinese ? "有效期（秒）" : "TTL in seconds"],
            ],
            "required": ["bucket", "key"],
        ]
    }

    public func displayDescription(for arguments: [String: ToolArgument]) -> String {
        let key = (arguments["key"]?.value as? String) ?? "?"
        return "生成签名链接 \(key)"
    }

    public func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }

    public var executionCapability: ToolExecutionCapability { .parallelReadOnly }

    public func execute(arguments: [String: ToolArgument]) async throws -> String {
        guard let bucket = (arguments["bucket"]?.value as? String), !bucket.isEmpty,
              let key = (arguments["key"]?.value as? String), !key.isEmpty
        else {
            throw ToolExecutionError.executionFailed(toolName: name, reason: "Missing bucket or key")
        }
        let ttl = min(max(ToolArgumentNumber.int(arguments["expires_in"]?.value) ?? 3600, 60), 7 * 24 * 3600)
        let client = try await MainActor.run { try access.requireClient() }
        let url = try client.presignedURL(bucket: bucket, key: key, expiresIn: TimeInterval(ttl))
        return url.absoluteString
    }
}
