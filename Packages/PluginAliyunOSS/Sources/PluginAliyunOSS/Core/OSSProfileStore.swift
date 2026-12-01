import Foundation
import Security

/// 连接配置的 JSON 持久化；Secret 单独进 Keychain。
public struct OSSProfileStore: Sendable {
    private let directory: URL
    private let fileURL: URL

    public init(directory: URL) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("connections.json")
    }

    public func load() -> [OSSProfile] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([OSSProfile].self, from: data)) ?? []
    }

    public func save(_ profiles: [OSSProfile]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profiles)
        try data.write(to: fileURL, options: .atomic)
    }
}

/// Keychain 中的 AccessKey Secret / STS Token 存储。
public struct OSSKeychain: Sendable {
    private let service: String

    public init(service: String) {
        self.service = service
    }

    public func save(_ credentials: OSSCredentials, for profileID: UUID) throws {
        let data = try JSONEncoder().encode(credentials)
        let account = profileID.uuidString
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let insertStatus = SecItemAdd(insert as CFDictionary, nil)
            guard insertStatus == errSecSuccess else {
                throw keychainError(insertStatus)
            }
        default:
            throw keychainError(status)
        }
    }

    public func load(for profileID: UUID) -> OSSCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(OSSCredentials.self, from: data)
    }

    public func delete(for profileID: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileID.uuidString,
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func keychainError(_ status: OSStatus) -> NSError {
        NSError(
            domain: NSOSStatusErrorDomain,
            code: Int(status),
            userInfo: [NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"]
        )
    }
}

/// Agent 工具与 UI 共享的当前连接句柄。
///
/// 工具是 Sendable 的不可变值，插件启动时注入同一个盒子，
/// 工具执行期回到主线程取最新的 client。
public final class OSSAccessBox: @unchecked Sendable {
    public init() {}

    @MainActor private var client: OSSClient?
    @MainActor private var connectionName: String?

    @MainActor
    public func update(client: OSSClient?, connectionName: String?) {
        self.client = client
        self.connectionName = connectionName
    }

    @MainActor
    public func requireClient() throws -> OSSClient {
        guard let client else { throw OSSClientError.missingCredentials }
        return client
    }

    @MainActor
    public func currentClientForUI() -> OSSClient? {
        client
    }

    @MainActor
    public func describeConnection() -> String? {
        connectionName
    }
}
