import Foundation

/// 访问 OSS 所需的最小凭据集合。Secret 只进 Keychain，不落 JSON。
public struct OSSCredentials: Sendable, Equatable, Codable {
    public var accessKeyID: String
    public var accessKeySecret: String
    public var securityToken: String?

    public init(accessKeyID: String, accessKeySecret: String, securityToken: String? = nil) {
        self.accessKeyID = accessKeyID
        self.accessKeySecret = accessKeySecret
        self.securityToken = securityToken
    }
}

/// 一条 OSS 连接配置（不含 Secret）。
public struct OSSProfile: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// 例如 `oss-cn-hangzhou.aliyuncs.com`，允许用户粘贴带 scheme 的完整地址。
    public var endpoint: String
    /// 例如 `cn-hangzhou`，仅用于展示与将来的 V4 签名。
    public var region: String
    public var accessKeyID: String
    public var defaultBucket: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        endpoint: String,
        region: String = "",
        accessKeyID: String,
        defaultBucket: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.region = region
        self.accessKeyID = accessKeyID
        self.defaultBucket = defaultBucket
        self.createdAt = createdAt
    }

    /// 去掉 scheme 与结尾斜杠后的 endpoint 主机名。
    public var normalizedEndpoint: String {
        var value = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://"] where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
        }
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && normalizedEndpoint.contains(".")
            && !accessKeyID.isEmpty
    }
}

public struct OSSBucket: Identifiable, Hashable, Sendable {
    public let name: String
    public let creationDate: Date?
    public let storageClass: String?

    public var id: String { name }

    public init(name: String, creationDate: Date? = nil, storageClass: String? = nil) {
        self.name = name
        self.creationDate = creationDate
        self.storageClass = storageClass
    }
}

public struct OSSObjectEntry: Identifiable, Hashable, Sendable {
    public enum Kind: Sendable {
        case folder
        case object
    }

    public let key: String
    public let kind: Kind
    public let size: Int64
    public let lastModified: Date?
    public let storageClass: String?
    public let etag: String?

    public var id: String { key }

    public init(
        key: String,
        kind: Kind,
        size: Int64 = 0,
        lastModified: Date? = nil,
        storageClass: String? = nil,
        etag: String? = nil
    ) {
        self.key = key
        self.kind = kind
        self.size = size
        self.lastModified = lastModified
        self.storageClass = storageClass
        self.etag = etag
    }

    public var displayName: String {
        switch kind {
        case .folder:
            let trimmed = key.hasSuffix("/") ? String(key.dropLast()) : key
            return trimmed.split(separator: "/").last.map(String.init) ?? key
        case .object:
            return key.split(separator: "/").last.map(String.init) ?? key
        }
    }
}

public struct OSSObjectPage: Sendable {
    public let entries: [OSSObjectEntry]
    public let nextContinuationToken: String?
    public let isTruncated: Bool

    public init(entries: [OSSObjectEntry], nextContinuationToken: String?, isTruncated: Bool) {
        self.entries = entries
        self.nextContinuationToken = nextContinuationToken
        self.isTruncated = isTruncated
    }
}

public struct OSSObjectHead: Sendable {
    public let key: String
    public let size: Int64
    public let lastModified: Date?
    public let contentType: String?
    public let etag: String?
    public let storageClass: String?
}

public enum OSSClientError: LocalizedError {
    case invalidEndpoint(String)
    case missingCredentials
    case http(status: Int, code: String?, message: String?, requestID: String?)
    case malformedResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let endpoint):
            return "Invalid OSS endpoint: \(endpoint)"
        case .missingCredentials:
            return "Missing AccessKey credentials for this connection."
        case .http(let status, let code, let message, let requestID):
            var parts: [String] = ["OSS request failed (HTTP \(status))"]
            if let code { parts.append(code) }
            if let message { parts.append(message) }
            if let requestID { parts.append("RequestId: \(requestID)") }
            return parts.joined(separator: " · ")
        case .malformedResponse(let detail):
            return "Unexpected OSS response: \(detail)"
        }
    }
}
