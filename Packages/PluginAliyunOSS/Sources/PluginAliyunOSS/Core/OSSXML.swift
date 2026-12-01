import Foundation

/// OSS 返回 XML 的最小解析器。
///
/// 只覆盖 Trove 用到的三种文档：ListBuckets、ListObjectsV2、Error。
public enum OSSXML {
    public static func parseBuckets(_ data: Data) throws -> [OSSBucket] {
        let delegate = ListBucketsDelegate()
        try parse(data, delegate: delegate)
        return delegate.buckets
    }

    public static func parseObjectPage(_ data: Data) throws -> OSSObjectPage {
        let delegate = ListObjectsDelegate()
        try parse(data, delegate: delegate)
        return OSSObjectPage(
            entries: delegate.entries,
            nextContinuationToken: delegate.nextContinuationToken,
            isTruncated: delegate.isTruncated
        )
    }

    public static func parseServiceError(_ data: Data) -> (code: String?, message: String?, requestID: String?)? {
        let delegate = ServiceErrorDelegate()
        guard (try? parse(data, delegate: delegate)) != nil else { return nil }
        guard delegate.code != nil || delegate.message != nil else { return nil }
        return (delegate.code, delegate.message, delegate.requestID)
    }

    // MARK: - Helpers

    static func parse(_ data: Data, delegate: some XMLParserDelegate) throws {
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else {
            throw OSSClientError.malformedResponse(
                parser.parserError?.localizedDescription ?? "XML parse failed"
            )
        }
    }

    static func date(from text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }
}

// MARK: - ListBuckets

private final class ListBucketsDelegate: NSObject, XMLParserDelegate {
    var buckets: [OSSBucket] = []

    private var elementStack: [String] = []
    private var currentName: String?
    private var currentCreationDate: String?
    private var currentStorageClass: String?
    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        elementStack.append(elementName)
        buffer = ""
        switch elementName {
        case "Bucket":
            currentName = nil
            currentCreationDate = nil
            currentStorageClass = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "Name":
            if elementStack.contains("Bucket") { currentName = value }
        case "CreationDate":
            if elementStack.contains("Bucket") { currentCreationDate = value }
        case "StorageClass":
            if elementStack.contains("Bucket") { currentStorageClass = value }
        case "Bucket":
            if let name = currentName, !name.isEmpty {
                buckets.append(
                    OSSBucket(
                        name: name,
                        creationDate: currentCreationDate.flatMap(OSSXML.date(from:)),
                        storageClass: currentStorageClass
                    )
                )
            }
        default:
            break
        }
        buffer = ""
        _ = elementStack.popLast()
    }
}

// MARK: - ListObjectsV2

private final class ListObjectsDelegate: NSObject, XMLParserDelegate {
    var entries: [OSSObjectEntry] = []
    var nextContinuationToken: String?
    var isTruncated = false

    private var elementStack: [String] = []
    private var buffer = ""

    private var currentKey: String?
    private var currentSize: Int64?
    private var currentLastModified: String?
    private var currentStorageClass: String?
    private var currentETag: String?
    private var inContents = false
    private var inCommonPrefixes = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        elementStack.append(elementName)
        buffer = ""
        switch elementName {
        case "Contents":
            inContents = true
            currentKey = nil
            currentSize = nil
            currentLastModified = nil
            currentStorageClass = nil
            currentETag = nil
        case "CommonPrefixes":
            inCommonPrefixes = true
            currentKey = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if inContents {
            switch elementName {
            case "Key": currentKey = value
            case "Size": currentSize = Int64(value)
            case "LastModified": currentLastModified = value
            case "StorageClass": currentStorageClass = value
            case "ETag": currentETag = value.replacingOccurrences(of: "\"", with: "")
            case "Contents":
                inContents = false
                if let key = currentKey, !key.isEmpty {
                    let isFolder = key.hasSuffix("/")
                    entries.append(
                        OSSObjectEntry(
                            key: key,
                            kind: isFolder ? .folder : .object,
                            size: currentSize ?? 0,
                            lastModified: currentLastModified.flatMap(OSSXML.date(from:)),
                            storageClass: currentStorageClass,
                            etag: currentETag
                        )
                    )
                }
            default:
                break
            }
        } else if inCommonPrefixes {
            switch elementName {
            case "Prefix": currentKey = value
            case "CommonPrefixes":
                inCommonPrefixes = false
                if let key = currentKey, !key.isEmpty {
                    entries.append(OSSObjectEntry(key: key, kind: .folder))
                }
            default:
                break
            }
        } else {
            switch elementName {
            case "NextContinuationToken":
                nextContinuationToken = value.isEmpty ? nil : value
            case "IsTruncated":
                isTruncated = value.lowercased() == "true"
            default:
                break
            }
        }
        buffer = ""
        _ = elementStack.popLast()
    }
}

// MARK: - Error

private final class ServiceErrorDelegate: NSObject, XMLParserDelegate {
    var code: String?
    var message: String?
    var requestID: String?

    private var buffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "Code": code = value
        case "Message": message = value
        case "RequestId": requestID = value
        default: break
        }
        buffer = ""
    }
}
