import MarkdownUI
import SwiftUI

extension Theme {
    static func changelog(accent: Color) -> Theme {
        Theme()
            .text {
                FontSize(13)
                ForegroundColor(.secondary)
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
                    }
                    .markdownMargin(top: .em(0.6), bottom: .em(0.3))
            }
            .heading2 { configuration in
                configuration.label
                    .markdownTextStyle {
                        FontSize(14)
                        FontWeight(.semibold)
                        ForegroundColor(.primary)
                    }
                    .markdownMargin(top: .em(0.5), bottom: .em(0.25))
            }
            .heading3 { configuration in
                configuration.label
                    .markdownTextStyle {
                        FontSize(13)
                        FontWeight(.semibold)
                        ForegroundColor(.primary)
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
