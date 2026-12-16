import SwiftUI

struct AccountSheetView: View {
    @EnvironmentObject private var appStore: AppStore
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    @State private var showAddAccount = false
    @State private var selectedAccountForDetail: Account?

    var body: some View {
        NavigationView {
            List {
                if let account = appStore.selectedAccount {
                    profileHeaderSection(account: account)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 20, leading: 0, bottom: 20, trailing: 0))

                    nameEmailSection(account: account)

                    accountIdentifierSection(account: account)

                    regionSection(account: account)

                } else {
                    emptyAccountSection
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 32, leading: 0, bottom: 32, trailing: 0))
                }

                if appStore.hasMultipleAccounts {
                    switchAccountSection
                }

                actionSection
            }
            .listStyle(.insetGrouped)
.listRowBackground(Color.clear)
.glassListBackground()
            .navigationTitle("apple_id".localized)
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
            .sheet(isPresented: $showAddAccount) {
                AddAccountView()
                    .environmentObject(appStore)
                    .environment(themeManager)
            }
            .sheet(item: $selectedAccountForDetail) { account in
                NavigationView {
                    AccountDetailView(account: account)
                }
                .environmentObject(appStore)
                .environment(themeManager)
            }
        }
    }

    private var emptyAccountSection: some View {
        VStack(spacing: 20) {
            Text("👤")
                .font(.app(size: 64))

            VStack(spacing: 8) {
                Text("sign_in_apple_id".localized)
                    .font(.app(size: 22, weight: .semibold))
                    .foregroundColor(themeManager.textPrimary)

                Text("sign_in_apple_id_desc".localized)
                    .font(.app(.subheadline))
                    .foregroundColor(themeManager.textSecondary)
                    .multilineTextAlignment(.center)
            }

            Button(action: {
                showAddAccount = true
            }) {
                Text("login_apple_id_btn".localized)
                    .font(.app(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(themeManager.accentColor)
                    .cornerRadius(14)
            }
            .padding(.horizontal, 32)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func profileHeaderSection(account: Account) -> some View {
        VStack(spacing: 16) {
            ZStack {
                AccountAvatarButton(size: 84)

                Circle()
                    .stroke(themeManager.accentColor.opacity(0.3), lineWidth: 3)
                    .frame(width: 94, height: 94)
            }

            VStack(spacing: 4) {
                Text(account.fullName.isEmpty ? account.email : account.fullName)
                    .font(.app(size: 24, weight: .bold))
                    .foregroundColor(themeManager.textPrimary)
                    .lineLimit(1)

                if !account.fullName.isEmpty {
                    Text(account.email)
                        .font(.app(.subheadline))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func nameEmailSection(account: Account) -> some View {
        Section {
            VStack(spacing: 0) {
                HStack {
                    Text("name".localized)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()
                    Text(account.fullName.isEmpty ? "-" : account.fullName)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                }
                .padding(.vertical, 10)

                Divider().overlay(themeManager.borderSecondary)
                    .padding(.leading, 16)

                HStack {
                    Text("apple_id_email".localized)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()
                    Text(account.email)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                }
                .padding(.vertical, 10)
            }
            .listRowBackground(Color.clear)
        } header: {
            Text("name_email_header".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private func accountIdentifierSection(account: Account) -> some View {
        Section {
            VStack(spacing: 0) {
                HStack {
                    Text("DSID")
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()
                    Text(account.dsPersonId.isEmpty ? "-" : account.dsPersonId)
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.vertical, 10)
            }
            .listRowBackground(Color.clear)
        } header: {
            Text("account_identifier_header".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private func regionSection(account: Account) -> some View {
        Section {
            HStack {
                Text("country_region".localized)
                    .font(.app(size: 15))
                    .foregroundColor(themeManager.textPrimary)
                Spacer()
                HStack(spacing: 6) {
                    Text(flag(country: account.countryCode))
                        .font(.app(size: 15))
                    Text(countryName(account.countryCode))
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textSecondary)
                }
            }
            .padding(.vertical, 10)
            .listRowBackground(Color.clear)
        } header: {
            Text("region_header".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private var switchAccountSection: some View {
        Section {
            ForEach(Array(appStore.savedAccounts.enumerated()), id: \.element.id) { index, account in
                Button(action: {
                    SoundEffects.play(.page)
                    appStore.switchToAccount(at: index)
                }) {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(themeManager.accentColor.opacity(0.15))
                            .frame(width: 36, height: 36)
                            .overlay(
                                Text(String(account.email.prefix(1)).uppercased())
                                    .font(.app(size: 14, weight: .semibold))
                                    .foregroundColor(themeManager.accentForeground)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.email)
                                .font(.app(size: 15))
                                .foregroundColor(themeManager.textPrimary)
                                .lineLimit(1)

                            Text(flag(country: account.countryCode) + " " + countryName(account.countryCode))
                                .font(.app(.caption2))
                                .foregroundColor(themeManager.textSecondary)
                        }

                        Spacer()

                        if index == appStore.selectedAccountIndex {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(themeManager.accentForeground)
                                .transition(.scale(scale: 0.4).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.clear)
            }
        } header: {
            Text("switch_account".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private var actionSection: some View {
        Section {
            Button(action: {
                showAddAccount = true
            }) {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                    Text("add_account".localized)
                        .font(.app(size: 15))
                        .foregroundColor(themeManager.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary.opacity(0.6))
                }
            }
            .listRowBackground(Color.clear)

            if appStore.selectedAccount != nil {
                Button(role: .destructive, action: {
                    logoutAccount()
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.red)
                        Text("sign_out".localized)
                            .font(.app(size: 15))
                            .foregroundColor(.red)
                        Spacer()
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
    }

    private func logoutAccount() {
        SoundEffects.play(.dismiss)
        appStore.logoutAccount()
        dismiss()
    }

    private func flag(country: String) -> String {
        let base: UInt32 = 127397
        var s = ""
        for v in country.uppercased().unicodeScalars {
            if let scalar = UnicodeScalar(base + v.value) {
                s.unicodeScalars.append(scalar)
            }
        }
        return s
    }

    private func countryName(_ code: String) -> String {
        let locale = LanguageManager.shared.locale
        return locale.localizedString(forRegionCode: code) ?? code.uppercased()
    }
}

#Preview {
    AccountSheetView()
        .environmentObject(AppStore.this)
        .environment(ThemeManager.shared)
}
