import MarkdownUI
import SwiftUI

extension Theme {
    @MainActor
    static func changelog(accent: Color) -> Theme {
        let family = AppFontResolver.familyName(for: ThemeManager.shared.fontFamily)
            .flatMap { AppFontResolver.postScriptName(family: $0, weight: .regular) }
            .map { FontProperties.Family.custom($0) }

        return Theme()
            .text {
                FontSize(13)
                ForegroundColor(.secondary)
                if let family { FontFamily(family) }
            }
            .code {
                FontFamilyVariant(.monospaced)
                FontSize(.em(0.9))
                BackgroundColor(Color.primary.opacity(0.07))
            }
            .link {
                ForegroundColor(accent)
                UnderlineStyle(.single)
            }
            .heading1 { configuration in
                configuration.label
                    .markdownTextStyle {
                        FontSize(15)
                        FontWeight(.bold)
                        ForegroundColor(.primary)
                        if let family { FontFamily(family) }
                    }
                    .markdownMargin(top: .em(0.6), bottom: .em(0.3))
            }
            .heading2 { configuration in
                configuration.label
                    .markdownTextStyle {
                        FontSize(14)
                        FontWeight(.semibold)
                        ForegroundColor(.primary)
                        if let family { FontFamily(family) }
                    }
                    .markdownMargin(top: .em(0.5), bottom: .em(0.25))
            }
            .heading3 { configuration in
                configuration.label
                    .markdownTextStyle {
                        FontSize(13)
                        FontWeight(.semibold)
                        ForegroundColor(.primary)
                        if let family { FontFamily(family) }
                    }
                    .markdownMargin(top: .em(0.4), bottom: .em(0.2))
            }
            .codeBlock { configuration in
                ScrollView(.horizontal, showsIndicators: false) {
                    configuration.label
                        .markdownTextStyle {
                            FontFamilyVariant(.monospaced)
                            FontSize(.em(0.86))
                            ForegroundColor(.primary)
                        }
                        .lineSpacing(2)
                        .padding(10)
                }
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .markdownMargin(top: .em(0.4), bottom: .em(0.4))
            }
            .blockquote { configuration in
                configuration.label
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(accent.opacity(0.45))
                            .frame(width: 2)
                    }
                    .markdownMargin(top: .em(0.3), bottom: .em(0.3))
            }
            .listItem { configuration in
                configuration.label
                    .markdownMargin(top: .em(0.2))
            }
    }
}
