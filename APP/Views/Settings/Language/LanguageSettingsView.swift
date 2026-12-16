import SwiftUI

struct LanguageSettingsView: View {
    @ObservedObject private var languageManager = LanguageManager.shared
    @Environment(ThemeManager.self) private var themeManager
    @Environment(\.dismiss) private var dismiss
    @State private var showRestartAlert = false
    @State private var selectedLanguage: AppLanguage = .system

    var body: some View {
        List {
            Section {
                ForEach(AppLanguage.allCases) { lang in
                    languageRow(language: lang)
                        .listRowBackground(Color.clear)
                }
            } header: {
                Text("language_select".localized)
                    .foregroundStyle(themeManager.textSecondary)
            }
        }
        .listStyle(.insetGrouped)
.listRowBackground(Color.clear)
.glassListBackground()
        .navigationTitle("language".localized)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            selectedLanguage = languageManager.currentLanguage
        }
        .alert("language_switch".localized, isPresented: $showRestartAlert) {
            Button("cancel".localized, role: .cancel) {
                selectedLanguage = languageManager.currentLanguage
            }
            Button("confirm_switch".localized) {
                SoundEffects.play(.success)
                languageManager.setLanguage(selectedLanguage)
                dismiss()
            }
        } message: {
            Text("language_switch_message".localized)
        }
    }

    private func languageRow(language: AppLanguage) -> some View {
        Button(action: {
            if language != languageManager.currentLanguage {
                SoundEffects.play(.tick)
                selectedLanguage = language
                showRestartAlert = true
            }
        }) {
            HStack(spacing: 12) {
                Text(language.flag)
                    .font(.app(size: 20))
                    .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(language.nativeName)
                        .font(.app(size: 16, weight: .medium))
                        .foregroundColor(themeManager.textPrimary)

                    if language != .system {
                        Text(language.displayName)
                            .font(.app(size: 13))
                            .foregroundColor(themeManager.textSecondary)
                    }
                }

                Spacer()

                if selectedLanguage == language {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(themeManager.accentForeground)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

}

#Preview {
    NavigationView {
        LanguageSettingsView()
            .environment(ThemeManager.shared)
    }
}
