import LumiUI
import SwiftUI

/// 新建 / 编辑 OSS 连接。Secret 只写 Keychain，编辑时留空表示保持不变。
public struct ConnectionEditorView: View {
    @ObservedObject private var model: TroveWorkspaceModel
    private let editing: OSSProfile?

    @Environment(\.dismiss) private var dismiss
    @LumiTheme private var theme

    @State private var name: String
    @State private var endpoint: String
    @State private var region: String
    @State private var accessKeyID: String
    @State private var accessKeySecret: String = ""
    @State private var securityToken: String = ""
    @State private var defaultBucket: String
    @State private var errorMessage: String?
    @State private var isTesting = false
    @State private var testResult: String?

    public init(model: TroveWorkspaceModel, editing: OSSProfile?) {
        self.model = model
        self.editing = editing
        _name = State(initialValue: editing?.name ?? "")
        _endpoint = State(initialValue: editing?.endpoint ?? "oss-cn-hangzhou.aliyuncs.com")
        _region = State(initialValue: editing?.region ?? "cn-hangzhou")
        _accessKeyID = State(initialValue: editing?.accessKeyID ?? "")
        _defaultBucket = State(initialValue: editing?.defaultBucket ?? "")
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(editing == nil ? TroveL10n.t("trove.connection.new") : TroveL10n.t("trove.connection.edit"))
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    field(TroveL10n.t("trove.field.name"), text: $name, prompt: "production")
                    field(TroveL10n.t("trove.field.endpoint"), text: $endpoint, prompt: "oss-cn-hangzhou.aliyuncs.com")
                    field(TroveL10n.t("trove.field.region"), text: $region, prompt: "cn-hangzhou")
                    field(TroveL10n.t("trove.field.accessKeyID"), text: $accessKeyID, prompt: "LTAI...")
                    secureField(
                        TroveL10n.t("trove.field.accessKeySecret"),
                        text: $accessKeySecret,
                        prompt: editing == nil
                            ? TroveL10n.t("trove.field.secret.placeholder")
                            : TroveL10n.t("trove.field.secret.keep")
                    )
                    secureField(TroveL10n.t("trove.field.securityToken"), text: $securityToken, prompt: TroveL10n.t("trove.field.optional"))
                    field(TroveL10n.t("trove.field.defaultBucket"), text: $defaultBucket, prompt: TroveL10n.t("trove.field.optional"))

                    if let testResult {
                        Text(testResult)
                            .font(.caption)
                            .foregroundStyle(testResult.hasPrefix("✓") ? Color.green : Color.orange)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }

            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)

            HStack(spacing: 8) {
                AppButton(
                    TroveL10n.t("trove.action.testConnection"),
                    style: .ghost,
                    size: .small
                ) {
                    testConnection()
                }
                .disabled(isTesting || accessKeyID.isEmpty)

                if isTesting {
                    ProgressView().controlSize(.mini)
                }

                Spacer()

                AppButton(TroveL10n.t("trove.action.cancel"), style: .ghost, size: .small) {
                    dismiss()
                }
                AppButton(
                    TroveL10n.t("trove.action.save"),
                    style: .primary,
                    size: .small
                ) {
                    save()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 460)
        .background(theme.background)
    }

    // MARK: - Fields

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
            TextField(prompt, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.callout)
        }
    }

    private func secureField(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
            SecureField(prompt, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.callout)
        }
    }

    // MARK: - Actions

    private func draftCredentials() -> OSSCredentials? {
        var secret = accessKeySecret
        if secret.isEmpty, let editing, let stored = model.credentials(for: editing.id) {
            secret = stored.accessKeySecret
        }
        guard !secret.isEmpty, !accessKeyID.isEmpty else { return nil }
        let token = securityToken.isEmpty ? nil : securityToken
        return OSSCredentials(accessKeyID: accessKeyID, accessKeySecret: secret, securityToken: token)
    }

    private func draftProfile() -> OSSProfile {
        OSSProfile(
            id: editing?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespaces),
            endpoint: endpoint.trimmingCharacters(in: .whitespaces),
            region: region.trimmingCharacters(in: .whitespaces),
            accessKeyID: accessKeyID.trimmingCharacters(in: .whitespaces),
            defaultBucket: defaultBucket.isEmpty ? nil : defaultBucket.trimmingCharacters(in: .whitespaces),
            createdAt: editing?.createdAt ?? Date()
        )
    }

    private func testConnection() {
        errorMessage = nil
        testResult = nil
        guard let credentials = draftCredentials() else {
            errorMessage = TroveL10n.t("trove.error.missingSecret")
            return
        }
        let profile = draftProfile()
        guard profile.isValid else {
            errorMessage = TroveL10n.t("trove.error.invalidProfile")
            return
        }
        isTesting = true
        Task {
            do {
                let client = try OSSClient(profile: profile, credentials: credentials)
                let buckets = try await client.listBuckets()
                testResult = "✓ " + TroveL10n.t("trove.status.bucketsCount", buckets.count)
            } catch {
                testResult = error.localizedDescription
            }
            isTesting = false
        }
    }

    private func save() {
        errorMessage = nil
        let profile = draftProfile()
        guard profile.isValid else {
            errorMessage = TroveL10n.t("trove.error.invalidProfile")
            return
        }
        guard let credentials = draftCredentials() else {
            errorMessage = TroveL10n.t("trove.error.missingSecret")
            return
        }
        do {
            if editing == nil {
                try model.addProfile(profile, secret: credentials)
            } else {
                let newSecret = accessKeySecret.isEmpty && securityToken.isEmpty ? nil : credentials
                try model.updateProfile(profile, secret: newSecret)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
