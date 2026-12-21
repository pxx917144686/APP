import SwiftUI

struct AccountSheetView: View {
    @EnvironmentObject private var appStore: AppStore
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss

    @State private var showAddAccount = false
    @State private var selectedAccountForDetail: Account?
    @State private var showAccountDetail = false

    var body: some View {
        NavigationStack {
            List {
                if let account = appStore.selectedAccount {
                    profileCard(account: account)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 16, leading: 0, bottom: 10, trailing: 0))

                    accountInfoCard(account: account)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))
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
            .glassPresentationBackground()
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
                    .glassPresentationBackground()
            }
            // 交互修复：账户详情改为栈内 push，不再 sheet 叠 sheet
            .navigationDestination(isPresented: $showAccountDetail) {
                if let account = selectedAccountForDetail {
                    AccountDetailView(account: account)
                        .environmentObject(appStore)
                        .environment(themeManager)
                }
            }
        }
    }

    private var emptyAccountSection: some View {
        VStack(spacing: 18) {
            Text("👤")
                .font(.app(size: 64))

            VStack(spacing: 6) {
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
            .padding(.top, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private func profileCard(account: Account) -> some View {
        VStack(spacing: 14) {
            // 交互修复：大头像点击打开账户详情（换头像入口在详情页的頭像上）
            Button {
                selectedAccountForDetail = account
                showAccountDetail = true
            } label: {
                ZStack {
                    AccountAvatarButton(size: 76, isEditable: false)

                    Circle()
                        .stroke(themeManager.accentColor.opacity(0.25), lineWidth: 2)
                        .frame(width: 88, height: 88)
                }
            }
            .buttonStyle(.plain)

            VStack(spacing: 6) {
                Text(account.fullName.isEmpty ? account.email : account.fullName)
                    .font(.app(size: 20, weight: .bold))
                    .foregroundColor(themeManager.textPrimary)
                    .lineLimit(1)
                    .multilineTextAlignment(.center)

                if !account.fullName.isEmpty {
                    Text(account.email)
                        .font(.app(size: 13))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .themedGlassCard(cornerRadius: AppCorner.r(20))
        .padding(.horizontal, 16)
    }

    private func accountInfoCard(account: Account) -> some View {
        VStack(spacing: 0) {
            infoRow(title: "name".localized, value: account.fullName.isEmpty ? "-" : account.fullName)

            cardDivider

            infoRow(title: "apple_id_email".localized, value: account.email)

            cardDivider

            infoRow(
                title: "dsid".localized,
                value: account.dsPersonId.isEmpty ? account.directoryServicesIdentifier : account.dsPersonId,
                monospaced: true
            )

            cardDivider

            infoRow(
                title: "country_region".localized,
                value: "\(flag(country: account.countryCode)) \(countryName(account.countryCode))"
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .themedGlassCard(cornerRadius: AppCorner.r(20))
        .padding(.horizontal, 16)
    }

    private func infoRow(title: String, value: String, monospaced: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.app(size: 14))
                .foregroundColor(themeManager.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(value)
                .font(monospaced ? .system(size: 13, design: .monospaced) : .app(size: 14))
                .foregroundColor(themeManager.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.vertical, 13)
    }

    private var cardDivider: some View {
        Divider()
            .overlay(themeManager.borderSecondary)
    }

    private var switchAccountSection: some View {
        Section {
            VStack(spacing: 0) {
                ForEach(Array(appStore.savedAccounts.enumerated()), id: \.element.id) { index, account in
                    if index > 0 {
                        cardDivider
                    }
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
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .themedGlassCard(cornerRadius: AppCorner.r(20))
            .padding(.horizontal, 16)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))
        } header: {
            Text("switch_account".localized)
                .foregroundStyle(themeManager.textSecondary)
        }
    }

    private var actionSection: some View {
        Section {
            VStack(spacing: 0) {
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
                            .foregroundStyle(themeManager.textSecondary)
                    }
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)

                if appStore.selectedAccount != nil {
                    cardDivider

                    Button(role: .destructive, action: {
                        logoutAccount()
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(ThemeManager.shared.statusDanger)
                            Text("sign_out".localized)
                                .font(.app(size: 15))
                                .foregroundColor(ThemeManager.shared.statusDanger)
                            Spacer()
                        }
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .themedGlassCard(cornerRadius: AppCorner.r(20))
            .padding(.horizontal, 16)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))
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
