import Foundation

/// 阿里云 OSS 的最小 REST 客户端（签名 V1）。
///
/// 只实现 Trove 需要的读/写操作：列桶、列对象、上传、下载、删除、
/// HEAD 元信息与签名 URL。所有请求走 HTTPS，凭据只在内存中参与签名。
public struct OSSClient: Sendable {
    public let profile: OSSProfile
    public let credentials: OSSCredentials

    private let session: URLSession
    private let userAgent = "Trove/0.1 (macOS)"

    public init(
        profile: OSSProfile,
        credentials: OSSCredentials,
        session: URLSession = .shared
    ) throws {
        guard !profile.normalizedEndpoint.isEmpty else {
            throw OSSClientError.invalidEndpoint(profile.endpoint)
        }
        guard !credentials.accessKeyID.isEmpty, !credentials.accessKeySecret.isEmpty else {
            throw OSSClientError.missingCredentials
        }
        self.profile = profile
        self.credentials = credentials
        self.session = session
    }

    // MARK: - Operations

    public func listBuckets() async throws -> [OSSBucket] {
        let request = try makeRequest(method: .GET, bucket: nil)
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try OSSXML.parseBuckets(data)
    }

    public func listObjects(
        bucket: String,
        prefix: String = "",
        delimiter: String = "/",
        continuationToken: String? = nil,
        maxKeys: Int = 1000
    ) async throws -> OSSObjectPage {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "list-type", value: "2"),
            URLQueryItem(name: "delimiter", value: delimiter),
            URLQueryItem(name: "max-keys", value: String(maxKeys)),
        ]
        if !prefix.isEmpty { items.append(URLQueryItem(name: "prefix", value: prefix)) }
        if let continuationToken, !continuationToken.isEmpty {
            items.append(URLQueryItem(name: "continuation-token", value: continuationToken))
        }
        let request = try makeRequest(method: .GET, bucket: bucket, queryItems: items)
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
        return try OSSXML.parseObjectPage(data)
    }

    public func upload(fileURL: URL, bucket: String, key: String, contentType: String?) async throws {
        var headers: [String: String] = [:]
        headers["Content-Type"] = contentType ?? Self.mimeType(for: fileURL.pathExtension)
        let request = try makeRequest(method: .PUT, bucket: bucket, key: key, headers: headers)
        let (data, response) = try await session.upload(for: request, fromFile: fileURL)
        try validate(response, data: data)
    }

    public func download(bucket: String, key: String, to destination: URL) async throws {
        let request = try makeRequest(method: .GET, bucket: bucket, key: key)
        let (temporaryURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OSSClientError.malformedResponse("Non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = (try? Data(contentsOf: temporaryURL)) ?? Data()
            throw Self.serviceError(status: http.statusCode, data: body)
        }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: temporaryURL, to: destination)
    }

    public func deleteObject(bucket: String, key: String) async throws {
        let request = try makeRequest(method: .DELETE, bucket: bucket, key: key)
        let (data, response) = try await session.data(for: request)
        try validate(response, data: data)
    }

    /// HEAD 对象元信息；对象不存在时返回 nil。
    public func headObject(bucket: String, key: String) async throws -> OSSObjectHead? {
        let request = try makeRequest(method: .HEAD, bucket: bucket, key: key)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OSSClientError.malformedResponse("Non-HTTP response")
        }
        if http.statusCode == 404 { return nil }
        try validate(response, data: data)
        let date = http.value(forHTTPHeaderField: "Last-Modified").flatMap(Self.parseHTTPDate)
        return OSSObjectHead(
            key: key,
            size: Int64(http.value(forHTTPHeaderField: "Content-Length") ?? "") ?? 0,
            lastModified: date,
            contentType: http.value(forHTTPHeaderField: "Content-Type"),
            etag: http.value(forHTTPHeaderField: "ETag")?.replacingOccurrences(of: "\"", with: ""),
            storageClass: http.value(forHTTPHeaderField: "x-oss-storage-class")
        )
    }

    /// 生成可在浏览器直接打开的签名 GET 链接（V1）。
    public func presignedURL(
        bucket: String,
        key: String,
        expiresIn: TimeInterval = 3600,
        now: Date = Date()
    ) throws -> URL {
        var ossHeaders: [String: String] = [:]
        if let token = credentials.securityToken, !token.isEmpty {
            ossHeaders["x-oss-security-token"] = token
        }
        let expires = OSSSigner.expiresTimestamp(now: now, ttl: expiresIn)
        let resource = OSSSigner.canonicalizedResource(bucket: bucket, key: key)
        let toSign = OSSSigner.presignStringToSign(
            method: .GET,
            expires: expires,
            ossHeaders: ossHeaders,
            resource: resource
        )
        let signature = OSSSigner.signature(stringToSign: toSign, secret: credentials.accessKeySecret)

        var items: [URLQueryItem] = [
            URLQueryItem(name: "OSSAccessKeyId", value: credentials.accessKeyID),
            URLQueryItem(name: "Expires", value: expires),
            URLQueryItem(name: "Signature", value: signature),
        ]
        if let token = ossHeaders["x-oss-security-token"] {
            items.append(URLQueryItem(name: "security-token", value: token))
        }
        return try makeURL(bucket: bucket, key: key, queryItems: items)
    }

    /// 不签名的公开访问 URL（用于公开读桶的提示）。
    public func publicURL(bucket: String, key: String?) throws -> URL {
        try makeURL(bucket: bucket, key: key, queryItems: [])
    }

    // MARK: - Request building

    private func makeURL(bucket: String?, key: String? = nil, queryItems: [URLQueryItem]) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        if let bucket, !bucket.isEmpty {
            components.host = "\(bucket).\(profile.normalizedEndpoint)"
        } else {
            components.host = profile.normalizedEndpoint
        }
        components.percentEncodedPath = "/" + OSSSigner.encodeKey(key ?? "")
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw OSSClientError.invalidEndpoint(profile.normalizedEndpoint)
        }
        return url
    }

    private func makeRequest(
        method: OSSHTTPMethod,
        bucket: String?,
        key: String? = nil,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        subresources: [String] = [],
        date: Date = Date()
    ) throws -> URLRequest {
        let url = try makeURL(bucket: bucket, key: key, queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.timeoutInterval = 60

        var allHeaders = headers
        allHeaders["Date"] = OSSSigner.httpDate(date)
        allHeaders["User-Agent"] = userAgent
        if let token = credentials.securityToken, !token.isEmpty {
            allHeaders["x-oss-security-token"] = token
        }

        let resource = OSSSigner.canonicalizedResource(bucket: bucket, key: key, subresources: subresources)
        let toSign = OSSSigner.stringToSign(
            method: method,
            contentMD5: headers["Content-MD5"] ?? "",
            contentType: headers["Content-Type"] ?? "",
            date: allHeaders["Date"] ?? "",
            ossHeaders: allHeaders,
            resource: resource
        )
        let signature = OSSSigner.signature(
            stringToSign: toSign,
            secret: credentials.accessKeySecret
        )
        allHeaders["Authorization"] = OSSSigner.authorization(
            accessKeyID: credentials.accessKeyID,
            signature: signature
        )

        for (name, value) in allHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    // MARK: - Response handling

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw OSSClientError.malformedResponse("Non-HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.serviceError(status: http.statusCode, data: data)
        }
    }

    private static func serviceError(status: Int, data: Data) -> OSSClientError {
        let parsed = OSSXML.parseServiceError(data)
        return .http(
            status: status,
            code: parsed?.code,
            message: parsed?.message,
            requestID: parsed?.requestID
        )
    }

    private static func parseHTTPDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: value)
    }

    private static func mimeType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "pdf": return "application/pdf"
        case "json": return "application/json"
        case "txt", "md", "log": return "text/plain; charset=utf-8"
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js": return "application/javascript"
        case "zip": return "application/zip"
        case "mp4": return "video/mp4"
        case "mp3": return "audio/mpeg"
        default: return "application/octet-stream"
        }
    }
}
