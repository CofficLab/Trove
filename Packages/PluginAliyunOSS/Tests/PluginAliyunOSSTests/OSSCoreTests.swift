import XCTest
@testable import PluginAliyunOSS

final class OSSSignerTests: XCTestCase {
    func testCanonicalizedResource() {
        XCTAssertEqual(OSSSigner.canonicalizedResource(bucket: "demo-bucket"), "/demo-bucket/")
        XCTAssertEqual(
            OSSSigner.canonicalizedResource(bucket: "demo-bucket", key: "a/b.txt"),
            "/demo-bucket/a/b.txt"
        )
        XCTAssertEqual(
            OSSSigner.canonicalizedResource(bucket: "demo-bucket", subresources: ["uploads", "delete"]),
            "/demo-bucket/?delete&uploads"
        )
        XCTAssertEqual(OSSSigner.canonicalizedResource(bucket: nil), "/")
    }

    func testCanonicalizedOSSHeaders() {
        let headers = [
            "X-OSS-Security-Token": " token ",
            "Content-Type": "text/plain",
            "x-oss-meta-b": "2",
            "x-oss-meta-a": "1",
        ]
        XCTAssertEqual(
            OSSSigner.canonicalizedOSSHeaders(headers),
            "x-oss-meta-a:1\nx-oss-meta-b:2\nx-oss-security-token:token\n"
        )
    }

    func testStringToSignHeaderAuth() {
        let value = OSSSigner.stringToSign(
            method: .PUT,
            contentType: "text/plain",
            date: "Thu, 01 Jan 1970 00:00:00 GMT",
            ossHeaders: ["x-oss-meta-a": "1"],
            resource: "/demo-bucket/a.txt"
        )
        XCTAssertEqual(
            value,
            "PUT\n\ntext/plain\nThu, 01 Jan 1970 00:00:00 GMT\nx-oss-meta-a:1\n/demo-bucket/a.txt"
        )
    }

    func testPresignStringToSignUsesExpires() {
        let value = OSSSigner.presignStringToSign(
            method: .GET,
            expires: "1700000000",
            ossHeaders: [:],
            resource: "/demo-bucket/a.txt"
        )
        XCTAssertEqual(value, "GET\n\n\n1700000000\n/demo-bucket/a.txt")
    }

    func testKnownHMACSHA1Vector() {
        let signature = OSSSigner.signature(
            stringToSign: "The quick brown fox jumps over the lazy dog",
            secret: "key"
        )
        XCTAssertEqual(signature, "3nybhbi3iqa8ino29wqQcBydtNk=")
    }

    func testHTTPDate() {
        let date = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(OSSSigner.httpDate(date), "Thu, 01 Jan 1970 00:00:00 GMT")
    }

    func testEncodeKey() {
        XCTAssertEqual(OSSSigner.encodeKey("a b/中文.txt"), "a%20b/%E4%B8%AD%E6%96%87.txt")
        XCTAssertEqual(OSSSigner.encodeKey("plain-name_1.2~3"), "plain-name_1.2~3")
        XCTAssertEqual(OSSSigner.encodeKey("q?x=1&y"), "q%3Fx%3D1%26y")
    }

    func testParentPrefix() {
        XCTAssertEqual(OSSSigner.parentPrefix(of: ""), "")
        XCTAssertEqual(OSSSigner.parentPrefix(of: "a/"), "")
        XCTAssertEqual(OSSSigner.parentPrefix(of: "a/b/"), "a/")
        XCTAssertEqual(OSSSigner.parentPrefix(of: "a/b/c"), "a/b/")
    }

    func testJoin() {
        XCTAssertEqual(OSSSigner.join(prefix: "", name: "file.txt"), "file.txt")
        XCTAssertEqual(OSSSigner.join(prefix: "a/", name: "file.txt"), "a/file.txt")
        XCTAssertEqual(OSSSigner.join(prefix: "a", name: "file.txt"), "a/file.txt")
    }
}

final class OSSXMLTests: XCTestCase {
    func testParseBuckets() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ListAllMyBucketsResult>
          <Owner><ID>owner-id</ID></Owner>
          <Buckets>
            <Bucket>
              <CreationDate>2024-01-02T03:04:05.000Z</CreationDate>
              <ExtranetEndpoint>oss-cn-hangzhou.aliyuncs.com</ExtranetEndpoint>
              <Location>oss-cn-hangzhou</Location>
              <Name>bucket-a</Name>
              <StorageClass>Standard</StorageClass>
            </Bucket>
            <Bucket>
              <CreationDate>2024-02-03T04:05:06.000Z</CreationDate>
              <Name>bucket-b</Name>
            </Bucket>
          </Buckets>
        </ListAllMyBucketsResult>
        """
        let buckets = try OSSXML.parseBuckets(Data(xml.utf8))
        XCTAssertEqual(buckets.map(\.name), ["bucket-a", "bucket-b"])
        XCTAssertEqual(buckets[0].storageClass, "Standard")
        XCTAssertNotNil(buckets[0].creationDate)
    }

    func testParseObjectPage() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ListBucketResult>
          <Name>bucket-a</Name>
          <Prefix>docs/</Prefix>
          <MaxKeys>100</MaxKeys>
          <Delimiter>/</Delimiter>
          <IsTruncated>true</IsTruncated>
          <NextContinuationToken>token-2</NextContinuationToken>
          <Contents>
            <Key>docs/readme.txt</Key>
            <LastModified>2024-01-02T03:04:05.000Z</LastModified>
            <ETag>"ABC123"</ETag>
            <Size>128</Size>
            <StorageClass>Standard</StorageClass>
          </Contents>
          <CommonPrefixes>
            <Prefix>docs/sub/</Prefix>
          </CommonPrefixes>
        </ListBucketResult>
        """
        let page = try OSSXML.parseObjectPage(Data(xml.utf8))
        XCTAssertTrue(page.isTruncated)
        XCTAssertEqual(page.nextContinuationToken, "token-2")
        XCTAssertEqual(page.entries.count, 2)

        let object = try XCTUnwrap(page.entries.first { $0.kind == .object })
        XCTAssertEqual(object.key, "docs/readme.txt")
        XCTAssertEqual(object.displayName, "readme.txt")
        XCTAssertEqual(object.size, 128)
        XCTAssertEqual(object.etag, "ABC123")

        let folder = try XCTUnwrap(page.entries.first { $0.kind == .folder })
        XCTAssertEqual(folder.key, "docs/sub/")
        XCTAssertEqual(folder.displayName, "sub")
    }

    func testParseServiceError() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Error>
          <Code>NoSuchKey</Code>
          <Message>The specified key does not exist.</Message>
          <RequestId>req-123</RequestId>
        </Error>
        """
        let error = try XCTUnwrap(OSSXML.parseServiceError(Data(xml.utf8)))
        XCTAssertEqual(error.code, "NoSuchKey")
        XCTAssertEqual(error.message, "The specified key does not exist.")
        XCTAssertEqual(error.requestID, "req-123")
    }
}

final class OSSProfileTests: XCTestCase {
    func testNormalizedEndpoint() {
        let profile = OSSProfile(
            name: "demo",
            endpoint: "https://oss-cn-hangzhou.aliyuncs.com/",
            accessKeyID: "ak"
        )
        XCTAssertEqual(profile.normalizedEndpoint, "oss-cn-hangzhou.aliyuncs.com")
        XCTAssertTrue(profile.isValid)

        let invalid = OSSProfile(name: " ", endpoint: "not-an-endpoint", accessKeyID: "")
        XCTAssertFalse(invalid.isValid)
    }

    func testStoreRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trove-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = OSSProfileStore(directory: directory)
        XCTAssertTrue(store.load().isEmpty)

        let profiles = [
            OSSProfile(name: "prod", endpoint: "oss-cn-beijing.aliyuncs.com", region: "cn-beijing", accessKeyID: "ak-1"),
            OSSProfile(name: "test", endpoint: "oss-cn-shanghai.aliyuncs.com", accessKeyID: "ak-2", defaultBucket: "demo"),
        ]
        try store.save(profiles)
        let loaded = store.load()
        XCTAssertEqual(loaded.map(\.id), profiles.map(\.id))
        XCTAssertEqual(loaded.map(\.name), profiles.map(\.name))
        XCTAssertEqual(loaded.map(\.endpoint), profiles.map(\.endpoint))
        XCTAssertEqual(loaded.map(\.accessKeyID), profiles.map(\.accessKeyID))
        XCTAssertEqual(loaded.map(\.defaultBucket), profiles.map(\.defaultBucket))
        for (loadedProfile, savedProfile) in zip(loaded, profiles) {
            // connections.json 用秒级 ISO8601，回读时间允许 1 秒以内偏差。
            XCTAssertLessThan(
                abs(loadedProfile.createdAt.timeIntervalSince(savedProfile.createdAt)),
                1
            )
        }

        try store.save([profiles[0]])
        let reloaded = store.load()
        XCTAssertEqual(reloaded.map(\.id), [profiles[0].id])
    }
}
