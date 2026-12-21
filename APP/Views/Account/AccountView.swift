import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct AccountView: View {
    @State private var addSheet = false
    @EnvironmentObject var appStore: AppStore
    @Environment(ThemeManager.self) var themeManager
    @State private var showDeleteAlert = false
    @State private var accountToDelete: Account?
    @State private var selectedAccountForDetail: Account?

    var body: some View {
        NavigationView {
            List {
                Section {
                    if let account = appStore.selectedAccount {
                        Button {
                            SoundEffects.play(.knock)
                            selectedAccountForDetail = account
                        } label: {
                            accountHeaderCard(account: account)
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .accessibilityHint("detail_action".localized)
                    } else {
                        emptyAccountCard
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    }
                }

                if appStore.hasMultipleAccounts {
                    Section {
                        ForEach(Array(appStore.savedAccounts.enumerated()), id: \.element.id) { index, account in
                            Button(action: {
                                SoundEffects.play(.page)
                                appStore.switchToAccount(at: index)
                            }) {
                                accountRow(account: account, isSelected: index == appStore.selectedAccountIndex)
                            }
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    SoundEffects.play(.warning)
                                    accountToDelete = account
                                    showDeleteAlert = true
                                } label: {
                                    Label("delete".localized, systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        Text("all_accounts".localized)
                            .foregroundStyle(themeManager.textSecondary)
                    }
                }

                Section {
                    Button(action: {
                        SoundEffects.play(.pop)
                        addSheet.toggle()
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 22))
                                .foregroundColor(ThemeManager.shared.statusSuccess)
                            Text("add_account".localized)
                                .font(.app(size: 15))
                                .foregroundColor(themeManager.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(Color.clear)

                    if appStore.selectedAccount != nil {
                        Button(role: .destructive, action: {
                            SoundEffects.play(.warning)
                            if let account = appStore.selectedAccount {
                                accountToDelete = account
                                showDeleteAlert = true
                            }
                        }) {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.portrait.and.arrow.right.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(ThemeManager.shared.statusDanger)
                                Text("logout".localized)
                                    .font(.app(size: 15))
                                    .foregroundColor(ThemeManager.shared.statusDanger)
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        .listRowBackground(Color.clear)
                    }
                }

                if let account = appStore.selectedAccount {
                    Section {
                        NavigationLink(destination: AccountDetailView(account: account)) {
                            HStack {
                                Text("region".localized)
                                    .font(.app(size: 15))
                                    .foregroundColor(themeManager.textPrimary)
                                Spacer()
                                Text("\(flag(country: account.countryCode)) \(countryName(account.countryCode))")
                                    .font(.app(size: 15))
                                    .foregroundColor(themeManager.textSecondary)
                            }
                            .padding(.vertical, 12)
                        }
                        .listRowBackground(Color.clear)

                        HStack {
                            Text("dsid".localized)
                                .font(.app(size: 15))
                                .foregroundColor(themeManager.textPrimary)
                            Spacer()
                            Text(account.directoryServicesIdentifier)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(themeManager.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.vertical, 12)
                        .listRowBackground(Color.clear)
                    } header: {
                        Text("account_info".localized)
                            .foregroundStyle(themeManager.textSecondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
.listRowBackground(Color.clear)
.glassListBackground()
            .navigationTitle("apple_id".localized)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if appStore.selectedAccount != nil {
                        Button("add".localized) { addSheet.toggle() }
                            .foregroundColor(themeManager.accentForeground)
                    }
                }
            }
            .sheet(isPresented: $addSheet) {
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
            .alert("confirm_delete".localized, isPresented: $showDeleteAlert) {
                Button("cancel".localized, role: .cancel) {
                    accountToDelete = nil
                }
                Button("delete".localized, role: .destructive) {
                    if let account = accountToDelete {
                        SoundEffects.play(.swipe)
                        if appStore.savedAccounts.count == 1 {
                            appStore.logoutAccount()
                        } else if appStore.savedAccounts.contains(where: { $0.id == account.id }) {
                            appStore.deleteAccount(account)
                        }
                        accountToDelete = nil
                    }
                }
            } message: {
                if let account = accountToDelete {
                    Text(String(format: "delete_account_message".localized, account.email))
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var emptyAccountCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 64))
                .foregroundColor(.secondary.opacity(0.5))

            VStack(spacing: 6) {
                Text("login_apple_id".localized)
                    .font(.app(size: 22, weight: .bold))
                    .foregroundColor(themeManager.textPrimary)

                Text("login_apple_id_desc".localized)
                    .font(.app(.subheadline))
                    .foregroundColor(themeManager.textSecondary)
            }

            Button(action: {
                addSheet.toggle()
            }) {
                Text("login_apple_id_btn".localized)
                    .font(.app(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(themeManager.accentColor)
                    .cornerRadius(14)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .themedGlassCard(cornerRadius: AppCorner.r(20))
        .padding(.horizontal, 16)
    }

    private func accountHeaderCard(account: Account) -> some View {
        HStack(spacing: 16) {
            AccountAvatarButton(size: 72)

            VStack(alignment: .leading, spacing: 6) {
                Text(account.fullName.isEmpty ? (account.name.isEmpty ? account.email : account.name) : account.fullName)
                    .font(.app(size: 22, weight: .bold))
                    .foregroundColor(themeManager.textPrimary)
                    .lineLimit(1)

                if !account.name.isEmpty {
                    Text(account.email)
                        .font(.app(.subheadline))
                        .foregroundColor(themeManager.textSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text(flag(country: account.countryCode))
                            .font(.app(.caption))
                        Text(countryName(account.countryCode))
                            .font(.app(.caption))
                            .foregroundColor(themeManager.textSecondary)
                    }

                    if !account.dsPersonId.isEmpty {
                        Text("DS: \(account.dsPersonId)")
                            .font(.app(.caption2))
                            .foregroundColor(themeManager.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.gray.opacity(0.15))
                            )
                    }
                }
                .padding(.top, 2)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 24)
        .themedGlassCard(cornerRadius: AppCorner.r(20))
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
    }

    private func accountRow(account: Account, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(themeManager.accentColor.opacity(0.15))
                .frame(width: 36, height: 36)
                .overlay(
                    Text(String(account.email.prefix(1)).uppercased())
                        .font(.app(size: 15, weight: .semibold))
                        .foregroundColor(themeManager.accentForeground)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(account.email)
                    .font(.app(size: 15, weight: .medium))
                    .foregroundColor(themeManager.textPrimary)
                    .lineLimit(1)

                Text(flag(country: account.countryCode) + " " + countryName(account.countryCode))
                    .font(.app(.caption2))
                    .foregroundColor(themeManager.textSecondary)
            }

            Spacer()

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(themeManager.accentForeground)
            }
        }
        .padding(.vertical, 2)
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
    AccountView()
        .environmentObject(AppStore.this)
        .environment(ThemeManager.shared)
}
