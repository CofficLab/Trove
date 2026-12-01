import CryptoKit
import Foundation

public enum OSSHTTPMethod: String, Sendable {
    case GET
    case PUT
    case POST
    case DELETE
    case HEAD
}

/// OSS 签名 V1（HMAC-SHA1）与请求路径编码。
///
/// 结构独立于网络层，便于用单元测试覆盖签名串与资源路径的构造规则。
public enum OSSSigner {
    // MARK: - Time

    public static func httpDate(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }

    public static func expiresTimestamp(now: Date = Date(), ttl: TimeInterval) -> String {
        String(Int(now.timeIntervalSince1970 + max(60, ttl)))
    }

    // MARK: - Canonicalization

    /// `CanonicalizedResource`：`/bucket/object`，子资源按字典序追加为 `?a&b=c`。
    ///
    /// 对象 key 使用原始字符（不转义）——服务端按解码后的路径计算签名。
    public static func canonicalizedResource(
        bucket: String?,
        key: String? = nil,
        subresources: [String] = []
    ) -> String {
        var resource = "/"
        if let bucket, !bucket.isEmpty {
            resource += bucket
            if let key, !key.isEmpty {
                resource += "/" + key
            } else {
                resource += "/"
            }
        }
        if !subresources.isEmpty {
            resource += "?" + subresources.sorted().joined(separator: "&")
        }
        return resource
    }

    /// `CanonicalizedOSSHeaders`：只取 `x-oss-*`，小写、按名字排序，每行 `name:value\n`。
    public static func canonicalizedOSSHeaders(_ headers: [String: String]) -> String {
        headers
            .map { (name: $0.key.lowercased(), value: $0.value.trimmingCharacters(in: .whitespaces)) }
            .filter { $0.name.hasPrefix("x-oss-") }
            .sorted { $0.name < $1.name }
            .map { "\($0.name):\($0.value)\n" }
            .joined()
    }

    /// Header 认证的待签串。
    public static func stringToSign(
        method: OSSHTTPMethod,
        contentMD5: String = "",
        contentType: String = "",
        date: String,
        ossHeaders: [String: String],
        resource: String
    ) -> String {
        "\(method.rawValue)\n\(contentMD5)\n\(contentType)\n\(date)\n\(canonicalizedOSSHeaders(ossHeaders))\(resource)"
    }

    /// 签名 URL 的待签串：Date 一栏换成过期时间戳。
    public static func presignStringToSign(
        method: OSSHTTPMethod,
        contentMD5: String = "",
        contentType: String = "",
        expires: String,
        ossHeaders: [String: String],
        resource: String
    ) -> String {
        "\(method.rawValue)\n\(contentMD5)\n\(contentType)\n\(expires)\n\(canonicalizedOSSHeaders(ossHeaders))\(resource)"
    }

    // MARK: - Signature

    public static func signature(stringToSign: String, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Data(stringToSign.utf8), using: key)
        return Data(mac).base64EncodedString()
    }

    public static func authorization(accessKeyID: String, signature: String) -> String {
        "OSS \(accessKeyID):\(signature)"
    }

    // MARK: - Encoding

    /// 按 RFC 3986 转义单个 key 段（保留 `/` 作为路径分隔符）。
    public static func encodeKey(_ key: String) -> String {
        var result = ""
        result.reserveCapacity(key.utf8.count)
        for byte in key.utf8 {
            switch byte {
            case 0x2F: // "/"
                result.append("/")
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x2E, 0x5F, 0x7E:
                result.append(Character(Unicode.Scalar(UInt32(byte))!))
            default:
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }

    /// 子目录前缀的父级；根目录返回空串。
    public static func parentPrefix(of prefix: String) -> String {
        var trimmed = prefix
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let index = trimmed.lastIndex(of: "/") else { return "" }
        return String(trimmed[...index])
    }

    public static func join(prefix: String, name: String) -> String {
        var base = prefix
        if !base.isEmpty, !base.hasSuffix("/") { base += "/" }
        return base + name
    }
}
