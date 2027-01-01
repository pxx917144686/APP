import SwiftUI
import LocalAuthentication

struct AccountDetailView: View {
    let account: Account
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var appStore: AppStore
    @Environment(ThemeManager.self) var themeManager
    @State private var showingDeleteAlert = false
    @State private var isPasswordVisible = false
    @State private var areSessionTokensVisible = false

    var body: some View {
        List {
            Section {
                accountHeader
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }

            Section {
                infoRow(title: "apple_id".localized, value: account.email, isEmail: true)
                infoRow(title: "name".localized, value: account.fullName)
            } header: {
                Text("basic_info".localized)
                    .foregroundStyle(themeManager.textSecondary)
            }

            Section {
                infoRow(title: "DSID", value: account.dsPersonId, isMonospaced: true)
            } header: {
                Text("account_identifier".localized)
                    .foregroundStyle(themeManager.textSecondary)
            }

            Section {
                HStack {
                    Text("country_region".localized)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()
                    Text("\(flag(country: account.countryCode)) \(countryName(account.countryCode))")
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textSecondary)
                }
                .listRowBackground(Color.clear)
            } header: {
                Text("region_title".localized)
                    .foregroundStyle(themeManager.textSecondary)
            }

            Section {
                HStack {
                    Text("password_token".localized)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()

                    if account.passwordToken.isEmpty {
                        Text("no_value".localized)
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(.secondary.opacity(0.5))
                    } else {
                        Text(isPasswordVisible ? account.passwordToken : String(repeating: "•", count: min(account.passwordToken.count, 16)))
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(themeManager.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 180, alignment: .trailing)

                        Button(action: {
                            toggleTokenVisibility()
                        }) {
                            Image(systemName: isPasswordVisible ? "eye.slash.fill" : "eye.fill")
                                .foregroundColor(themeManager.accentForeground)
                                .font(.system(size: 14))
                        }
                        .padding(.leading, 4)
                        .accessibilityLabel(isPasswordVisible ? "hide_password".localized : "show_password".localized)
                    }
                }
                .listRowBackground(Color.clear)
            } header: {
                Text("auth_info".localized)
                    .foregroundStyle(themeManager.textSecondary)
            } footer: {
                Text("password_token_hint".localized)
                    .foregroundStyle(themeManager.textSecondary)
            }

            Section {
                Button(role: .destructive, action: {
                    showingDeleteAlert = true
                }) {
                    HStack {
                        Spacer()
                        Text("delete_this_account".localized)
                            .font(.app(size: 16, weight: .medium))
                        Spacer()
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
.listRowBackground(Color.clear)
.glassListBackground()
.glassPresentationBackground()
        .navigationTitle("account_detail".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("back".localized) {
                    dismiss()
                }
                .font(.app(size: 17, weight: .semibold))
                .foregroundColor(themeManager.accentForeground)
            }
        }
        .alert("delete_account".localized, isPresented: $showingDeleteAlert) {
            Button("cancel".localized, role: .cancel) {
                showingDeleteAlert = false
            }
            Button("delete".localized, role: .destructive) {
                deleteAccount()
            }
        } message: {
            Text(String(format: "delete_account_confirm_detail".localized, account.email))
        }
    }

    private var accountHeader: some View {
        VStack(spacing: 12) {
            AccountAvatarButton(size: 80)

            VStack(spacing: 4) {
                Text(account.fullName.isEmpty ? account.email : account.fullName)
                    .font(.app(size: 22, weight: .bold))
                    .foregroundColor(themeManager.textPrimary)

                if !account.fullName.isEmpty {
                    Text(account.email)
                        .font(.app(.subheadline))
                        .foregroundColor(themeManager.textSecondary)
                }

                HStack(spacing: 6) {
                    Text(flag(country: account.countryCode))
                        .font(.app(.caption))
                    Text(countryName(account.countryCode))
                        .font(.app(.caption))
                        .foregroundColor(themeManager.textSecondary)
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .themedGlassCard(cornerRadius: AppCorner.r(16))
        .padding(.horizontal, 16)
    }

    private func infoRow(title: String, value: String, isEmail: Bool = false, isMonospaced: Bool = false) -> some View {
        HStack {
            Text(title)
                .font(.app(size: 15))
                .foregroundColor(themeManager.textPrimary)
            Spacer()
            if value.isEmpty {
                Text("no_value".localized)
                    .font(.app(size: 15))
                    .foregroundColor(.secondary.opacity(0.5))
            } else {
                Text(value)
                    .font(isMonospaced ? .system(size: 14, design: .monospaced) : .system(size: 15))
                    .foregroundColor(themeManager.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(Color.clear)
    }

    private func flag(country code: String) -> String {
        guard code.count == 2 else { return "🌐" }
        let base: UInt32 = 0x1F1E6
        var scalars = String.UnicodeScalarView()
        for scalar in code.uppercased().unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { return "🌐" }
            if let flagScalar = Unicode.Scalar(base + (scalar.value - 65)) {
                scalars.append(flagScalar)
            } else {
                return "🌐"
            }
        }
        return scalars.count == 2 ? String(scalars) : "🌐"
    }

    private func countryName(_ code: String) -> String {
        RegionNames.localizedName(for: code)
    }

    private func toggleTokenVisibility() {
        if isPasswordVisible {
            isPasswordVisible = false
            return
        }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isPasswordVisible = true
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: "auth_info".localized) { success, _ in
            guard success else { return }
            DispatchQueue.main.async {
                isPasswordVisible = true
            }
        }
    }

    private func deleteAccount() {
        SoundEffects.play(.dismiss)
        AppStore.this.deleteAccount(account)
        dismiss()
    }

}
