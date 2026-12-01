import Foundation

/// Trove 工作区状态：连接配置、桶列表、对象浏览与文件操作。
@MainActor
public final class TroveWorkspaceModel: ObservableObject {
    public let accessBox = OSSAccessBox()

    @Published public private(set) var profiles: [OSSProfile] = []
    @Published public private(set) var selectedProfileID: UUID?
    @Published public private(set) var buckets: [OSSBucket] = []
    @Published public private(set) var currentBucket: String?
    @Published public private(set) var prefix: String = ""
    @Published public private(set) var entries: [OSSObjectEntry] = []
    @Published public private(set) var hasMore = false
    @Published public private(set) var isLoading = false
    @Published public private(set) var isBusy = false
    @Published public var searchText: String = ""
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var statusMessage: String?

    private let store: OSSProfileStore
    private let keychain: OSSKeychain
    private var continuationToken: String?

    public init(dataDirectory: URL, keychainService: String) {
        self.store = OSSProfileStore(directory: dataDirectory)
        self.keychain = OSSKeychain(service: keychainService)
        loadProfiles()
    }

    // MARK: - Derived state

    public var selectedProfile: OSSProfile? {
        profiles.first { $0.id == selectedProfileID }
    }

    public var hasConnections: Bool { !profiles.isEmpty }

    public func credentials(for profileID: UUID) -> OSSCredentials? {
        guard let stored = keychain.load(for: profileID) else { return nil }
        var credentials = stored
        if credentials.accessKeyID.isEmpty,
           let profile = profiles.first(where: { $0.id == profileID }) {
            credentials.accessKeyID = profile.accessKeyID
        }
        return credentials
    }

    public var filteredEntries: [OSSObjectEntry] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = query.isEmpty
            ? entries
            : entries.filter { $0.key.lowercased().contains(query) || $0.displayName.lowercased().contains(query) }
        return filtered.sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind == .folder }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    public var canEnterParent: Bool { !prefix.isEmpty }

    // MARK: - Connections

    public func loadProfiles() {
        profiles = store.load().sorted { $0.createdAt < $1.createdAt }
        if selectedProfileID == nil, let first = profiles.first {
            selectProfile(first.id)
        } else if let id = selectedProfileID, !profiles.contains(where: { $0.id == id }) {
            selectProfile(profiles.first?.id)
        }
    }

    public func addProfile(_ profile: OSSProfile, secret: OSSCredentials) throws {
        var updated = profiles
        updated.append(profile)
        try store.save(updated)
        try keychain.save(secret, for: profile.id)
        profiles = updated.sorted { $0.createdAt < $1.createdAt }
        selectProfile(profile.id)
    }

    public func updateProfile(_ profile: OSSProfile, secret: OSSCredentials?) throws {
        var updated = profiles
        guard let index = updated.firstIndex(where: { $0.id == profile.id }) else { return }
        updated[index] = profile
        try store.save(updated)
        if let secret {
            try keychain.save(secret, for: profile.id)
        }
        let wasSelected = selectedProfileID == profile.id
        profiles = updated.sorted { $0.createdAt < $1.createdAt }
        if wasSelected {
            selectProfile(profile.id)
        }
    }

    public func deleteProfile(_ id: UUID) throws {
        var updated = profiles
        updated.removeAll { $0.id == id }
        try store.save(updated)
        keychain.delete(for: id)
        if selectedProfileID == id {
            selectedProfileID = nil
        }
        profiles = updated
        if selectedProfileID == nil {
            selectProfile(profiles.first?.id)
        }
    }

    public func selectProfile(_ id: UUID?) {
        guard selectedProfileID != id || buckets.isEmpty else { return }
        selectedProfileID = id
        buckets = []
        currentBucket = nil
        prefix = ""
        entries = []
        continuationToken = nil
        hasMore = false
        rebuildClient()
        guard id != nil else { return }
        Task { await connect() }
    }

    public func makeClient(for profile: OSSProfile, credentials: OSSCredentials) throws -> OSSClient {
        try OSSClient(profile: profile, credentials: credentials)
    }

    private func rebuildClient() {
        guard let profile = selectedProfile, let credentials = credentials(for: profile.id) else {
            accessBox.update(client: nil, connectionName: nil)
            return
        }
        let client = try? OSSClient(profile: profile, credentials: credentials)
        accessBox.update(client: client, connectionName: profile.name)
    }

    // MARK: - Loading

    public func connect() async {
        guard selectedProfile != nil else { return }
        await refreshBuckets()
        if let defaultBucket = selectedProfile?.defaultBucket,
           !defaultBucket.isEmpty,
           buckets.contains(where: { $0.name == defaultBucket }) {
            await openBucket(defaultBucket)
        }
    }

    public func refreshBuckets() async {
        guard let client = accessBox.currentClientForUI() else { return }
        isLoading = true
        errorMessage = nil
        do {
            buckets = try await client.listBuckets()
            statusMessage = TroveL10n.t("trove.status.bucketsCount", buckets.count)
        } catch {
            buckets = []
            report(error)
        }
        isLoading = false
    }

    public func openBucket(_ bucket: String) async {
        currentBucket = bucket
        prefix = ""
        entries = []
        continuationToken = nil
        hasMore = false
        await refreshObjects()
    }

    public func enterFolder(_ entry: OSSObjectEntry) async {
        guard entry.kind == .folder else { return }
        await navigate(to: entry.key)
    }

    public func goUp() async {
        guard !prefix.isEmpty else { return }
        await navigate(to: OSSSigner.parentPrefix(of: prefix))
    }

    public func navigate(to newPrefix: String) async {
        prefix = newPrefix
        entries = []
        continuationToken = nil
        hasMore = false
        await refreshObjects()
    }

    public func refreshObjects() async {
        guard let client = accessBox.currentClientForUI(), let bucket = currentBucket else { return }
        isLoading = true
        errorMessage = nil
        do {
            let page = try await client.listObjects(bucket: bucket, prefix: prefix)
            entries = page.entries
            continuationToken = page.nextContinuationToken
            hasMore = page.isTruncated
            statusMessage = TroveL10n.t("trove.status.objectsCount", entries.count)
        } catch {
            entries = []
            report(error)
        }
        isLoading = false
    }

    public func loadMore() async {
        guard let client = accessBox.currentClientForUI(),
              let bucket = currentBucket,
              let token = continuationToken,
              !isLoading
        else { return }
        isLoading = true
        do {
            let page = try await client.listObjects(
                bucket: bucket,
                prefix: prefix,
                continuationToken: token
            )
            entries.append(contentsOf: page.entries)
            continuationToken = page.nextContinuationToken
            hasMore = page.isTruncated
        } catch {
            report(error)
        }
        isLoading = false
    }

    // MARK: - File actions

    @discardableResult
    public func upload(fileURLs: [URL]) async -> Int {
        guard let client = accessBox.currentClientForUI(), let bucket = currentBucket else { return 0 }
        isBusy = true
        errorMessage = nil
        var uploaded = 0
        var failures: [String] = []
        for url in fileURLs {
            let key = OSSSigner.join(prefix: prefix, name: url.lastPathComponent)
            do {
                try await client.upload(fileURL: url, bucket: bucket, key: key, contentType: nil)
                uploaded += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        isBusy = false
        if failures.isEmpty {
            statusMessage = TroveL10n.t("trove.status.uploaded", uploaded)
            await refreshObjects()
        } else {
            errorMessage = failures.joined(separator: "\n")
        }
        return uploaded
    }

    public func download(_ entry: OSSObjectEntry, to url: URL) async {
        guard let client = accessBox.currentClientForUI(), let bucket = currentBucket else { return }
        isBusy = true
        errorMessage = nil
        do {
            try await client.download(bucket: bucket, key: entry.key, to: url)
            statusMessage = TroveL10n.t("trove.status.downloaded", entry.displayName)
        } catch {
            report(error)
        }
        isBusy = false
    }

    public func delete(_ targets: [OSSObjectEntry]) async {
        guard let client = accessBox.currentClientForUI(), let bucket = currentBucket else { return }
        isBusy = true
        errorMessage = nil
        var deleted = 0
        do {
            for entry in targets {
                switch entry.kind {
                case .object:
                    try await client.deleteObject(bucket: bucket, key: entry.key)
                    deleted += 1
                case .folder:
                    deleted += try await deleteFolder(entry.key, bucket: bucket, client: client)
                }
            }
            statusMessage = TroveL10n.t("trove.status.deleted", deleted)
            await refreshObjects()
        } catch {
            report(error)
        }
        isBusy = false
    }

    private func deleteFolder(_ folderPrefix: String, bucket: String, client: OSSClient) async throws -> Int {
        var token: String?
        var deleted = 0
        repeat {
            let page = try await client.listObjects(
                bucket: bucket,
                prefix: folderPrefix,
                delimiter: "",
                continuationToken: token
            )
            for entry in page.entries where entry.kind == .object {
                try await client.deleteObject(bucket: bucket, key: entry.key)
                deleted += 1
            }
            token = page.nextContinuationToken
            if !page.isTruncated { break }
        } while token != nil
        return deleted
    }

    public func signedURL(for entry: OSSObjectEntry, expiresIn: TimeInterval = 3600) throws -> URL {
        guard entry.kind == .object else {
            throw OSSClientError.malformedResponse("Folders have no signed URL")
        }
        guard let client = accessBox.currentClientForUI(), let bucket = currentBucket else {
            throw OSSClientError.missingCredentials
        }
        return try client.presignedURL(bucket: bucket, key: entry.key, expiresIn: expiresIn)
    }

    public func objectInfo(_ entry: OSSObjectEntry) async -> OSSObjectHead? {
        guard let client = accessBox.currentClientForUI(), let bucket = currentBucket else { return nil }
        return try? await client.headObject(bucket: bucket, key: entry.key)
    }

    // MARK: - Feedback

    public func report(_ error: Error) {
        errorMessage = error.localizedDescription
    }

    public func dismissError() {
        errorMessage = nil
    }

    public func setStatus(_ message: String) {
        statusMessage = message
    }
}
