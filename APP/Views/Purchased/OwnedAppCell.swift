import UIKit

final class OwnedAppCell: UICollectionViewCell {
    static let reuseIdentifier = "OwnedAppCell"
    static let preferredHeight: CGFloat = 72
    static let iconPointSize = CGSize(width: 48, height: 48)
    static let iconCornerRadius: CGFloat = 12

    private let iconView = UIImageView()
    private let nameLabel = UILabel()
    private let bundleLabel = UILabel()
    private let versionLabel = UILabel()
    private let actionButton = UIButton(type: .custom)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)

    private var iconKey = ""
    private var showsVersion = true
    private var action: (() -> Void)?

    private static var fonts: (name: UIFont, bundle: UIFont, version: UIFont, action: UIFont)?

    static func invalidateFonts() {
        fonts = nil
    }

    private static func resolvedFonts() -> (name: UIFont, bundle: UIFont, version: UIFont, action: UIFont) {
        if let fonts { return fonts }
        let value = (
            name: UIFont.app(size: 17),
            bundle: UIFont.app(size: 12),
            version: UIFont.app(size: 11),
            action: UIFont.app(size: 13, weight: .semibold)
        )
        fonts = value
        return value
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupSubviews() {
        iconView.contentMode = .scaleAspectFill
        iconView.isOpaque = false

        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        bundleLabel.numberOfLines = 1
        bundleLabel.lineBreakMode = .byTruncatingTail
        versionLabel.numberOfLines = 1

        actionButton.addTarget(self, action: #selector(handleAction), for: .touchUpInside)
        actionButton.layer.cornerCurve = .continuous
        actionButton.titleLabel?.textAlignment = .center

        activityIndicator.hidesWhenStopped = true

        contentView.addSubview(iconView)
        contentView.addSubview(nameLabel)
        contentView.addSubview(bundleLabel)
        contentView.addSubview(versionLabel)
        contentView.addSubview(actionButton)
        contentView.addSubview(activityIndicator)

        contentView.heightAnchor.constraint(equalToConstant: Self.preferredHeight).isActive = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = contentView.bounds
        let inset: CGFloat = 16
        let iconSide = Self.iconPointSize.width
        let iconRect = CGRect(
            x: inset,
            y: (bounds.height - iconSide) / 2,
            width: iconSide,
            height: iconSide
        )
        iconView.frame = iconRect

        let buttonWidth: CGFloat = 76
        let buttonHeight: CGFloat = 30
        let buttonX = bounds.width - inset - buttonWidth
        actionButton.frame = CGRect(
            x: buttonX,
            y: (bounds.height - buttonHeight) / 2,
            width: buttonWidth,
            height: buttonHeight
        )
        actionButton.layer.cornerRadius = buttonHeight / 2
        activityIndicator.center = CGPoint(
            x: actionButton.frame.midX,
            y: bounds.height / 2
        )

        let textX = iconRect.maxX + 12
        let textWidth = max(0, buttonX - 8 - textX)
        let top: CGFloat = showsVersion ? 12 : 18

        nameLabel.frame = CGRect(x: textX, y: top, width: textWidth, height: 21)
        bundleLabel.frame = CGRect(x: textX, y: top + 22, width: textWidth, height: 15)
        versionLabel.frame = CGRect(x: textX, y: top + 39, width: textWidth, height: 14)
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        guard let attributes = layoutAttributes.copy() as? UICollectionViewLayoutAttributes else {
            return layoutAttributes
        }
        attributes.frame.size.height = Self.preferredHeight
        return attributes
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        iconKey = ""
        iconView.image = nil
        action = nil
        nameLabel.text = nil
        bundleLabel.text = nil
        versionLabel.text = nil
        setDownloading(false)
    }

    func configure(app: OwnedApp, downloading: Bool, action: @escaping () -> Void) {
        let fonts = Self.resolvedFonts()
        self.action = action

        nameLabel.text = app.name
        nameLabel.font = fonts.name
        bundleLabel.text = app.bundleID
        bundleLabel.font = fonts.bundle
        showsVersion = !app.version.isEmpty
        versionLabel.text = showsVersion ? "v\(app.version)" : nil
        versionLabel.font = fonts.version
        versionLabel.isHidden = !showsVersion

        actionButton.titleLabel?.font = fonts.action
        actionButton.setTitle("download".localized, for: .normal)
        actionButton.accessibilityLabel = "download".localized

        setDownloading(downloading)
        loadIcon(app.iconURL)
        applyTheme(ThemeManager.shared)
        setNeedsLayout()
    }

    func setDownloading(_ downloading: Bool) {
        actionButton.isHidden = downloading
        if downloading {
            activityIndicator.isHidden = false
            activityIndicator.startAnimating()
        } else {
            activityIndicator.stopAnimating()
            activityIndicator.isHidden = true
        }
    }

    func applyTheme(_ theme: ThemeManager) {
        nameLabel.textColor = UIColor(theme.textPrimary)
        bundleLabel.textColor = UIColor(theme.textSecondary)
        versionLabel.textColor = UIColor(theme.textSecondary)
        actionButton.setTitleColor(.white, for: .normal)
        actionButton.backgroundColor = UIColor(theme.accentColor)
        activityIndicator.color = UIColor(theme.textSecondary)
    }

    private func loadIcon(_ url: URL?) {
        guard let url else {
            iconKey = ""
            iconView.image = nil
            return
        }

        let key = url.absoluteString
        iconKey = key

        if let cached = IconImageStore.shared.cachedImage(
            for: url,
            pointSize: Self.iconPointSize,
            cornerRadius: Self.iconCornerRadius
        ) {
            iconView.image = cached
            return
        }

        iconView.image = nil
        IconImageStore.shared.image(
            for: url,
            pointSize: Self.iconPointSize,
            cornerRadius: Self.iconCornerRadius
        ) { [weak self] image in
            guard let self, self.iconKey == key else { return }
            self.iconView.image = image
        }
    }

    @objc private func handleAction() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        action?()
    }
}
