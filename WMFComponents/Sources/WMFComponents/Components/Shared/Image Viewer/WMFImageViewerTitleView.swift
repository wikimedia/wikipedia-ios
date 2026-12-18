import UIKit

/// A two-line title for the navigation bar: the title over a smaller subtitle, both centered.
final class WMFImageViewerTitleView: UIStackView {

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    init(title: String, subtitle: String?) {
        super.init(frame: .zero)
        axis = .vertical
        alignment = .center
        spacing = 4

        let theme = WMFAppEnvironment.current.theme
        titleLabel.text = title
        titleLabel.textColor = theme.text
        addArrangedSubview(titleLabel)
        if let subtitle {
            subtitleLabel.text = subtitle
            subtitleLabel.textColor = theme.secondaryText
            addArrangedSubview(subtitleLabel)
        }

        updateFonts(for: WMFAppEnvironment.current.traitCollection.preferredContentSizeCategory)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in
            view.updateFonts(for: view.traitCollection.preferredContentSizeCategory)
        }

        isAccessibilityElement = true
        accessibilityLabel = [title, subtitle].compactMap { $0 }.joined(separator: ", ")
        accessibilityTraits = .header
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateFonts(for category: UIContentSizeCategory) {
        let traitCollection = UITraitCollection(preferredContentSizeCategory: min(category, .extraLarge))
        titleLabel.font = WMFFont.for(.semiboldTitle3, compatibleWith: traitCollection)
        subtitleLabel.font = WMFFont.for(.footnote, compatibleWith: traitCollection)
    }
}
