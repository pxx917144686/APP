import Foundation
import SwiftUI
import Combine

@MainActor
class AppStore: ObservableObject {
    static let this = AppStore()

    private static let selectedIndexDefaultsKey = "ipatool.swift.selectedAccountIndex"

    @Published var savedAccounts: [Account] = []

    @Published var selectedAccount: Account? = nil

    @Published var selectedAccountIndex: Int = 0

    /// 登录前选的验证码渠道（自动 / 受信任设备 / 短信），和 TestFlight
    /// 登录页共用同一个 UserDefaults 偏好。
    @Published var verificationChannel: VerificationChannelPreference = .stored {
        didSet { VerificationChannelPreference.stored = verificationChannel }
    }
    /// 渠道登录进行中、原生层在等用户输验证码时为 true，登录页据此
    /// 显示输码框；码由 submitVerificationCode 交给 relay，不再调
    /// loginAccount。
    @Published var requiresVerificationCode = false
    /// 多个受信任手机号时弹出的候选列表。
    @Published private(set) var verificationPhones: [TFLogin.TrustedPhone] = []
    @Published var showVerificationPhonePicker = false
    /// 本次登录 Apple 实际下发验证码的渠道，用于输码页的动态提示。
    @Published private(set) var verificationChallenge: TFLogin.VerificationChannel?
    /// GSA 码复用失败后为 true：GSA 双重验证已过，但 Store 不接受
    /// 同一码，登录页应提示用户再输一个 Store 新下发的验证码，
    /// 第二次提交走旧的 authenticateWith2FA。
    @Published private(set) var channelCodeReuseFailed = false

    private var codeRelay: TFLogin.CodeRelay?
    private var phoneRelay: TFLogin.PhoneRelay?

    private init() {
        loadAccounts()
        Task { await restoreSessionIfNeeded() }
    }

    private func loadAccounts() {
        let allAccounts = AuthenticationManager.shared.loadAllSavedAccounts()
        savedAccounts = allAccounts

        if !allAccounts.isEmpty {
            let storedIndex = UserDefaults.standard.integer(forKey: Self.selectedIndexDefaultsKey)
            let safeIndex = (storedIndex >= 0 && storedIndex < allAccounts.count) ? storedIndex : 0
            selectedAccount = allAccounts[safeIndex]
            selectedAccountIndex = safeIndex
        } else {
            selectedAccount = nil
            selectedAccountIndex = 0
            UserDefaults.standard.removeObject(forKey: Self.selectedIndexDefaultsKey)
        }
    }

    func persistSelectedIndex() {
        if savedAccounts.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.selectedIndexDefaultsKey)
        } else {
            UserDefaults.standard.set(selectedAccountIndex, forKey: Self.selectedIndexDefaultsKey)
        }
    }

    private func restoreSessionIfNeeded() async {
        guard let account = selectedAccount else { return }
        AuthenticationManager.shared.setCookies(account.cookies)
        let isValid = await AuthenticationManager.shared.validateAccount(account)
        if isValid {
            let refreshed = AuthenticationManager.shared.refreshCookies(for: account)
            selectedAccount = refreshed
            if let idx = savedAccounts.firstIndex(where: { $0.email == refreshed.email }) {
                savedAccounts[idx] = refreshed
            }
            try? AuthenticationManager.shared.saveAllAccounts(savedAccounts)
            _ = SessionManager.shared
        } else if savedAccounts.count > 1 {
            logoutAccount()
        } else {
            for c in HTTPCookieStorage.shared.cookies ?? [] where c.domain.lowercased().contains("apple.com") {
                HTTPCookieStorage.shared.deleteCookie(c)
            }
            NotificationCenter.default.post(name: .sessionInvalid, object: nil)
        }
    }

    func loginAccount(email: String, password: String, code: String?) async throws {
        let account: Account
        if let c = code, !c.isEmpty {
            // 第二次提交：自动渠道的旧流程，或渠道码复用失败后用户新输的
            // Store 验证码，都走 authenticateWith2FA。
            account = try await AuthenticationManager.shared.authenticateWith2FA(
                email: email,
                password: password,
                code: c
            )
            channelCodeReuseFailed = false
            requiresVerificationCode = false
        } else if verificationChannel.needsExplicitChannel {
            // 选了“受信任设备”/“短信”：GSA 先行按所选渠道发码，
            // 本调用会在等验证码时挂起，登录页通过 requiresVerificationCode
            // 显示输码框，码经 submitVerificationCode 交给 relay。
            account = try await loginWithExplicitChannel(email: email, password: password)
        } else {
            account = try await AuthenticationManager.shared.authenticate(
                email: email,
                password: password,
                mfa: nil
            )
        }

        if let existingIndex = savedAccounts.firstIndex(where: { $0.email == account.email }) {
            savedAccounts[existingIndex] = account
            selectedAccountIndex = existingIndex
        } else {
            savedAccounts.append(account)
            selectedAccountIndex = savedAccounts.count - 1
        }
        selectedAccount = account
        persistSelectedIndex()
        StoreRequest.shared.savePassword(password, for: account.email)
        try? AuthenticationManager.shared.saveAllAccounts(savedAccounts)
    }

    private func loginWithExplicitChannel(email: String, password: String) async throws -> Account {
        requiresVerificationCode = false
        channelCodeReuseFailed = false
        verificationChallenge = nil
        verificationPhones = []
        showVerificationPhonePicker = false
        let relay = TFLogin.CodeRelay(onRequest: { [weak self] in
            Task { @MainActor in self?.requiresVerificationCode = true }
        })
        codeRelay = relay
        let phones = TFLogin.PhoneRelay(onRequest: { [weak self] choices in
            Task { @MainActor in
                self?.verificationPhones = choices
                self?.showVerificationPhonePicker = true
            }
        })
        phoneRelay = phones
        do {
            let account = try await AuthenticationManager.shared.authenticateWithChannel(
                email: email,
                password: password,
                channel: verificationChannel,
                codeRelay: relay,
                phoneRelay: phones,
                onChallenge: { [weak self] channel in
                    Task { @MainActor in self?.verificationChallenge = channel }
                }
            )
            requiresVerificationCode = false
            showVerificationPhonePicker = false
            verificationPhones = []
            return account
        } catch let error as ChannelLoginError where error == .codeReuseFailed {
            // GSA 已通过，Store 不认复用的码：不重做 GSA，让登录页
            // 再要一个 Store 新下发的码，第二次提交走 authenticateWith2FA。
            channelCodeReuseFailed = true
            requiresVerificationCode = true
            showVerificationPhonePicker = false
            verificationPhones = []
            throw StoreError.codeRequired
        } catch {
            cancelPendingVerification()
            throw error
        }
    }

    /// 渠道登录进行中，用户在输码框输完 6 位码后调这个，不要再调
    /// loginAccount（那会另起一次登录）。
    func submitVerificationCode(_ code: String) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        requiresVerificationCode = false
        if let relay = codeRelay {
            Task { await relay.submit(code) }
        }
    }

    func selectVerificationPhone(_ phoneID: Int64) {
        showVerificationPhonePicker = false
        if let relay = phoneRelay {
            Task { await relay.select(phoneID) }
        }
    }

    func cancelVerificationPhoneSelection() {
        showVerificationPhonePicker = false
        verificationPhones = []
        if let relay = phoneRelay {
            Task { await relay.cancel() }
            phoneRelay = nil
        }
        cancelPendingVerification()
    }

    func cancelPendingVerification() {
        requiresVerificationCode = false
        showVerificationPhonePicker = false
        verificationPhones = []
        if let relay = codeRelay {
            Task { await relay.cancel() }
            codeRelay = nil
        }
        if let relay = phoneRelay {
            Task { await relay.cancel() }
            phoneRelay = nil
        }
    }

    func logoutAccount() {
        guard let currentAccount = selectedAccount else { return }
        deleteAccount(currentAccount)
    }

    func deleteAccount(_ account: Account) {
        if let index = savedAccounts.firstIndex(where: { $0.email == account.email }) {
            savedAccounts.remove(at: index)

            if savedAccounts.isEmpty {
                selectedAccount = nil
                selectedAccountIndex = 0
            } else {
                selectedAccountIndex = min(index, savedAccounts.count - 1)
                selectedAccount = savedAccounts[selectedAccountIndex]
            }
        }
        for c in HTTPCookieStorage.shared.cookies ?? [] where c.domain.lowercased().contains("apple.com") {
            HTTPCookieStorage.shared.deleteCookie(c)
        }
        try? AuthenticationManager.shared.saveAllAccounts(savedAccounts)
        persistSelectedIndex()
    }

    func refreshAccount() {
        loadAccounts()
        objectWillChange.send()
    }

    func switchToAccount(at index: Int) {
        guard index >= 0 && index < savedAccounts.count else { return }
        selectedAccountIndex = index
        selectedAccount = savedAccounts[index]
        persistSelectedIndex()
        Task { await restoreSessionIfNeeded() }
    }

    func switchToAccount(_ account: Account) {
        if let index = savedAccounts.firstIndex(where: { $0.email == account.email }) {
            switchToAccount(at: index)
        }
    }

    func updateAccount(_ account: Account) {
        selectedAccount = account
        if let index = savedAccounts.firstIndex(where: { $0.email == account.email }) {
            savedAccounts[index] = account
        }
        try? AuthenticationManager.shared.saveAllAccounts(savedAccounts)
        persistSelectedIndex()
    }

    func refreshCurrentAccount() async throws {
        guard let account = selectedAccount else {
            return
        }

        AuthenticationManager.shared.setCookies(account.cookies)

        if await AuthenticationManager.shared.validateAccount(account) {
            let updatedAccount = AuthenticationManager.shared.refreshCookies(for: account)
            selectedAccount = updatedAccount
            if let idx = savedAccounts.firstIndex(where: { $0.email == updatedAccount.email }) {
                savedAccounts[idx] = updatedAccount
            }
            try? AuthenticationManager.shared.saveAllAccounts(savedAccounts)
            persistSelectedIndex()
        } else {
            logoutAccount()
        }
    }

    func setCurrentAccountCookies() {
        guard let account = selectedAccount else {
            return
        }
        AuthenticationManager.shared.setCookies(account.cookies)
    }

    var currentAccountRegion: String {
        return selectedAccount?.countryCode ?? ""
    }

    var allAccountRegions: [String] {
        return savedAccounts.map { $0.countryCode }
    }

    var hasMultipleAccounts: Bool {
        return savedAccounts.count > 1
    }
}
