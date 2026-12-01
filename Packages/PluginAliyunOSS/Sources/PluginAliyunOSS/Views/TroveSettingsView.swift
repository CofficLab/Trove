import LumiUI
import SwiftUI

/// 设置窗口里的「对象存储」页：连接管理与默认连接设置。
public struct TroveSettingsView: View {
    @ObservedObject private var model: TroveWorkspaceModel

    @LumiTheme private var theme
    @State private var editingProfile: OSSProfile?
    @State private var showNewConnection = false

    public init(model: TroveWorkspaceModel) {
        self.model = model
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AppSectionLabel(TroveL10n.t("trove.settings.connections"))

                if model.profiles.isEmpty {
                    AppEmptyState(
                        icon: "point.3.connected.trianglepath.dotted",
                        title: TroveL10n.t("trove.no.connection.title"),
                        description: TroveL10n.t("trove.no.connection.description"),
                        actionTitle: TroveL10n.t("trove.action.addConnection")
                    ) {
                        showNewConnection = true
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    VStack(spacing: 1) {
                        ForEach(model.profiles) { profile in
                            profileRow(profile)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(theme.surface)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                AppButton(
                    TroveL10n.t("trove.action.addConnection"),
                    systemImage: "plus",
                    style: .secondary,
                    size: .small
                ) {
                    editingProfile = nil
                    showNewConnection = true
                }

                Text(TroveL10n.t("trove.settings.hint"))
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: 620, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background)
        .sheet(isPresented: $showNewConnection) {
            ConnectionEditorView(model: model, editing: nil)
        }
        .sheet(item: $editingProfile) { profile in
            ConnectionEditorView(model: model, editing: profile)
        }
    }

    private func profileRow(_ profile: OSSProfile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "cloud.fill")
                .font(.caption)
                .foregroundStyle(profile.id == model.selectedProfileID ? theme.primary : theme.textSecondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.callout)
                    .foregroundStyle(theme.textPrimary)
                Text(profile.normalizedEndpoint)
                    .font(.caption2)
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            if profile.id == model.selectedProfileID {
                Text(TroveL10n.t("trove.settings.active"))
                    .font(.caption2)
                    .foregroundStyle(theme.primary)
            }

            AppButton(TroveL10n.t("trove.action.edit"), style: .ghost, size: .small) {
                editingProfile = profile
            }
            AppButton(TroveL10n.t("trove.action.delete"), style: .ghost, size: .small) {
                try? model.deleteProfile(profile.id)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
