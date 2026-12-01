import AppKit
import LumiUI
import SwiftUI

/// Trove 主工作区：左侧连接/桶，右侧对象浏览与文件操作。
public struct TroveWorkspaceView: View {
    @ObservedObject private var model: TroveWorkspaceModel
    @LumiTheme private var theme

    @State private var selection: Set<String> = []
    @State private var showNewConnection = false
    @State private var showDeleteConfirm = false
    @State private var pendingDelete: [OSSObjectEntry] = []

    public init(model: TroveWorkspaceModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 220)
            Rectangle()
                .fill(theme.divider)
                .frame(width: 1)
            mainArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.background)
        .sheet(isPresented: $showNewConnection) {
            ConnectionEditorView(model: model, editing: nil)
        }
        .confirmationDialog(
            TroveL10n.t("trove.delete.confirm.title"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(TroveL10n.t("trove.action.delete"), role: .destructive) {
                let targets = pendingDelete
                pendingDelete = []
                Task {
                    await model.delete(targets)
                    selection = []
                }
            }
            Button(TroveL10n.t("trove.action.cancel"), role: .cancel) {}
        } message: {
            Text(TroveL10n.t("trove.delete.confirm.message", pendingDelete.count))
        }
        .onChange(of: model.currentBucket) {
            selection = []
        }
        .onChange(of: model.prefix) {
            selection = []
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                AppSectionLabel(TroveL10n.t("trove.buckets.title"))
                Spacer()
                AppIconButton(systemImage: "plus", label: nil) {
                    showNewConnection = true
                }
                .help(TroveL10n.t("trove.action.addConnection"))
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            connectionMenu
                .padding(.horizontal, 8)
                .padding(.bottom, 8)

            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)

            if model.buckets.isEmpty {
                AppEmptyState(
                    icon: "shippingbox",
                    title: TroveL10n.t("trove.buckets.empty.title"),
                    description: TroveL10n.t("trove.buckets.empty.description"),
                    size: .compact
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(model.buckets) { bucket in
                            AppSidebarRow(
                                title: bucket.name,
                                systemImage: "shippingbox",
                                isSelected: model.currentBucket == bucket.name
                            ) {
                                Task { await model.openBucket(bucket.name) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if model.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .padding(8)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var connectionMenu: some View {
        if model.hasConnections {
            Menu {
                ForEach(model.profiles) { profile in
                    Button {
                        model.selectProfile(profile.id)
                    } label: {
                        if profile.id == model.selectedProfileID {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
                Divider()
                Button(TroveL10n.t("trove.action.addConnection")) {
                    showNewConnection = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.caption)
                    Text(model.selectedProfile?.name ?? TroveL10n.t("trove.connection.select"))
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(theme.textSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(theme.surface)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        } else {
            AppButton(
                TroveL10n.t("trove.action.addConnection"),
                systemImage: "plus",
                style: .secondary,
                size: .small,
                fillsWidth: true
            ) {
                showNewConnection = true
            }
        }
    }

    // MARK: - Main area

    private var mainArea: some View {
        VStack(spacing: 0) {
            headerBar
            if let error = model.errorMessage {
                errorBanner(error)
            }
            content
            footerBar
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            breadcrumb
            Spacer()
            AppIconButton(systemImage: "arrow.clockwise") {
                Task {
                    if model.currentBucket != nil {
                        await model.refreshObjects()
                    } else {
                        await model.refreshBuckets()
                    }
                }
            }
            .help(TroveL10n.t("trove.action.refresh"))

            AppIconButton(systemImage: "square.and.arrow.up") {
                uploadFiles()
            }
            .disabled(model.currentBucket == nil || model.isBusy)
            .help(TroveL10n.t("trove.action.upload"))

            AppIconButton(systemImage: "arrow.down.circle") {
                downloadSelected()
            }
            .disabled(selectedObjects.count != 1 || model.isBusy)
            .help(TroveL10n.t("trove.action.download"))

            AppIconButton(systemImage: "link") {
                copySignedURL()
            }
            .disabled(selectedObjects.count != 1 || model.isBusy)
            .help(TroveL10n.t("trove.action.copyURL"))

            AppIconButton(systemImage: "trash") {
                let targets = selectedEntries
                guard !targets.isEmpty else { return }
                pendingDelete = targets
                showDeleteConfirm = true
            }
            .disabled(selectedEntries.isEmpty || model.isBusy)
            .help(TroveL10n.t("trove.action.delete"))
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
        }
    }

    private var breadcrumb: some View {
        HStack(spacing: 4) {
            if let bucket = model.currentBucket {
                Button {
                    Task { await model.navigate(to: "") }
                } label: {
                    Text(bucket)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(theme.textPrimary)
                }
                .buttonStyle(.plain)

                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(theme.textSecondary)
                    Button {
                        Task { await model.navigate(to: segment.prefix) }
                    } label: {
                        Text(segment.name)
                            .font(.callout)
                            .foregroundStyle(index == segments.count - 1 ? theme.textPrimary : theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(TroveL10n.t("trove.objects.noBucket.title"))
                    .font(.callout)
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private var segments: [(name: String, prefix: String)] {
        guard !model.prefix.isEmpty else { return [] }
        var result: [(String, String)] = []
        var accumulated = ""
        for component in model.prefix.split(separator: "/") {
            accumulated += component + "/"
            result.append((String(component), accumulated))
        }
        return result
    }

    @ViewBuilder
    private var content: some View {
        if !model.hasConnections {
            AppEmptyState(
                icon: "cloud",
                title: TroveL10n.t("trove.no.connection.title"),
                description: TroveL10n.t("trove.no.connection.description"),
                actionTitle: TroveL10n.t("trove.action.addConnection")
            ) {
                showNewConnection = true
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.currentBucket == nil {
            AppEmptyState(
                icon: "shippingbox",
                title: TroveL10n.t("trove.objects.noBucket.title"),
                description: TroveL10n.t("trove.objects.noBucket.description")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.isLoading && model.entries.isEmpty {
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(TroveL10n.t("trove.loading"))
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.filteredEntries.isEmpty {
            AppEmptyState(
                icon: "tray",
                title: TroveL10n.t("trove.objects.empty.title"),
                description: TroveL10n.t("trove.objects.empty.description"),
                actionTitle: TroveL10n.t("trove.action.upload")
            ) {
                uploadFiles()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            objectList
        }
    }

    private var objectList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.filteredEntries) { entry in
                    ObjectRow(
                        entry: entry,
                        isSelected: selection.contains(entry.id)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        handleOpen(entry)
                    }
                    .onTapGesture {
                        selection = [entry.id]
                    }
                    .contextMenu {
                        contextMenu(for: entry)
                    }
                }
                if model.hasMore {
                    AppButton(
                        TroveL10n.t("trove.action.loadMore"),
                        style: .ghost,
                        size: .small
                    ) {
                        Task { await model.loadMore() }
                    }
                    .padding(10)
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for entry: OSSObjectEntry) -> some View {
        if entry.kind == .folder {
            Button(TroveL10n.t("trove.action.open")) {
                handleOpen(entry)
            }
        } else {
            Button(TroveL10n.t("trove.action.download")) {
                download(entry)
            }
            Button(TroveL10n.t("trove.action.copyURL")) {
                copySignedURL(for: entry)
            }
        }
        Divider()
        Button(TroveL10n.t("trove.action.delete"), role: .destructive) {
            pendingDelete = [entry]
            showDeleteConfirm = true
        }
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            if model.isBusy {
                ProgressView().controlSize(.mini)
            }
            Text(model.statusMessage ?? "")
                .font(.caption2)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
            Spacer()
            Text("\(model.filteredEntries.count)")
                .font(.caption2)
                .foregroundStyle(theme.textTertiary)
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .lineLimit(3)
            Spacer()
            AppIconButton(systemImage: "xmark") {
                model.dismissError()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - Selection helpers

    private var selectedEntries: [OSSObjectEntry] {
        model.entries.filter { selection.contains($0.id) }
    }

    private var selectedObjects: [OSSObjectEntry] {
        selectedEntries.filter { $0.kind == .object }
    }

    private func handleOpen(_ entry: OSSObjectEntry) {
        switch entry.kind {
        case .folder:
            Task { await model.enterFolder(entry) }
        case .object:
            download(entry)
        }
    }

    // MARK: - Actions

    private func uploadFiles() {
        guard model.currentBucket != nil else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        Task {
            await model.upload(fileURLs: panel.urls)
        }
    }

    private func downloadSelected() {
        guard let entry = selectedObjects.first else { return }
        download(entry)
    }

    private func download(_ entry: OSSObjectEntry) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = entry.displayName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await model.download(entry, to: url)
        }
    }

    private func copySignedURL() {
        guard let entry = selectedObjects.first else { return }
        copySignedURL(for: entry)
    }

    private func copySignedURL(for entry: OSSObjectEntry) {
        do {
            let url = try model.signedURL(for: entry)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(url.absoluteString, forType: .string)
            model.setStatus(TroveL10n.t("trove.status.copied"))
        } catch {
            model.report(error)
        }
    }
}

// MARK: - Row

private struct ObjectRow: View {
    let entry: OSSObjectEntry
    let isSelected: Bool

    @LumiTheme private var theme
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.kind == .folder ? "folder.fill" : "doc")
                .font(.caption)
                .foregroundStyle(entry.kind == .folder ? theme.primary : theme.textSecondary)
                .frame(width: 16)

            Text(entry.displayName)
                .font(.callout)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 12)

            Text(entry.kind == .folder ? "—" : TroveFormat.size(entry.size))
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
                .frame(width: 90, alignment: .trailing)

            Text(TroveFormat.date(entry.lastModified))
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
                .frame(width: 150, alignment: .trailing)

            Text(entry.storageClass ?? "")
                .font(.caption2)
                .foregroundStyle(theme.textTertiary)
                .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(rowBackground)
        .onHover { isHovered = $0 }
    }

    private var rowBackground: Color {
        if isSelected { return theme.primary.opacity(0.14) }
        if isHovered { return theme.surface.opacity(0.6) }
        return .clear
    }
}
