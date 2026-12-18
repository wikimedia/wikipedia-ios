import Foundation
import UIKit

public enum WMFIcon {
    
    static let checkmark = UIImage(named: "checkmark", in: .module, with: nil)
    static let close = UIImage(named: "close", in: .module, with: nil)
    static let closeCircle = UIImage(named: "close-circle", in: .module, with: nil)
    static let exclamationPointCircle = UIImage(named: "exclamation-point-circle", in: .module, with: nil)
    static let find = UIImage(named: "find", in: .module, with: nil)
    static let findInPage = UIImage(named: "find-in-page", in: .module, with: nil)
    static let link = UIImage(named: "link", in: .module, with: nil)
    static let media = UIImage(named: "media", in: .module, with: nil)
    static let more = UIImage(named: "more", in: .module, with: nil)
    public static let pencil = UIImage(named: "pencil", in: .module, with: nil)
    static let editHistory = UIImage(named: "edit-history", in: .module, with: nil)
    static let plus = UIImage(named: "plus", in: .module, with: nil)
    static let plusCircle = UIImage(named: "plus-circle", in: .module, with: nil)
    static let replace = UIImage(named: "replace", in: .module, with: nil)
    static let thank = UIImage(named: "thank", in: .module, with: nil)
    static let thankFill = UIImage(named: "thank-fill", in: .module, with: nil)
    static let userContributions = UIImage(named: "user-contribution", in: .module, with: nil)
    public static let externalLink = UIImage(named: "external-link", in: .module, with: nil)
    static let bot = UIImage(named: "bot", in: .module, with: nil)
    public static let temp = UIImage(named: "temp", in: .module, with: nil)
    public static let checkPhoto = UIImage(named: "photo-badge-checkmark", in: .module, with: nil) // Use SFSymbol once target is iOS17+
    public static let addPhoto = UIImage(named: "photo-badge-plus", in: .module, with: nil) // Use SFSymbol once target is iOS17+
    public static let error = UIImage(named: "error", in: .module, with: nil)
    public static let personCircleX = UIImage(named: "person-circle-x", in: .module, with: nil) // Use SFSymbol once target is iOS17+

    // Settings icons
    public static let settingsLanguage = UIImage(named: "settings-language", in: .module, with: nil)
    public static let language = UIImage(named: "language", in: .module, with: nil)
    public static let settingsExplore = UIImage(named: "settings-explore", in: .module, with: nil)
    public static let settingsPreferences = UIImage(named: "settings-preferences", in: .module, with: nil)
    public static let settingsClearCache = UIImage(named: "settings-clear-cache", in: .module, with: nil)
    public static let settingsPrivacy = UIImage(named: "settings-privacy", in: .module, with: nil)

    public static let anonymous = UIImage(named: "user-anonymous", in: .module, with: nil)
    public static let closeTabs = UIImage(named: "close-tabs", in: .module, with: nil)
    public static let contributionsIcon = (UIImage(named: "user_contributions", in: .module, with: nil))
    public static let share = UIImage(named: "swipe-action-share", in: .module, with: nil)
    /// Three connected dots, from the Year in Review design. No SF Symbol has this shape.
    static let yearInReviewShare = UIImage(named: "yir-share", in: .module, with: nil)
    public static let delete = UIImage(named: "swipe-action-delete", in: .module, with: nil)

    // Project icons
    public static let commons = UIImage(named: "project-icons/commons", in: .module, with: nil)
    static let wikidata = UIImage(named: "project-icons/wikidata", in: .module, with: nil)
    static let wikipediaW = UIImage(named: "W", in: .module, with: nil)
    static let wikipediaGlobe = UIImage(named: "globe_yir", in: .module, with: nil)

    // License
    static let ccLicense = UIImage(named: "project-icons/license-cc", in: .module, with: nil)

    // Onboarding
    /// A hand swiping up beside an arrow. The Year in Review swipe hint shows it.
    static let swipeUpGesture = UIImage(named: "swipe_up_gesture", in: .module, with: nil)

}

public enum WMFSFSymbolIcon {
    case arrowUpForward
    case checkmark
    case checkmarkCircleFill
    case checkmarkSquareFill
    case square
    case squareSplit
    case star
    case starSquare
    case starFill
    case starCircleFill
    case person
    case personFilled
    case personFilledbadgeMinus
    case starLeadingHalfFilled
    case heart
    case heartFilled
    case conversation
    case quoteOpening
    case link
    case curlybraces
    case photo
    case addPhoto
    case docTextMagnifyingGlass
    case magnifyingGlass
    case listBullet
    case listNumber
    case increaseIndent
    case decreaseIndent
    case chevronUp
    case chevronDown
    case chevronBackward
    case chevronForward
    case bold
    case italic
    case exclamationMarkCircle
    case exclamationMarkCircleFill
    case exclamationMarkTriangle
    case exclamationMarkTriangleFill
    case textFormatSuperscript
    case textFormatSubscript
    case underline
    case strikethrough
    case multiplyCircleFill
    case chevronRightCircle
    case close
    case closeCircleFill
    case ellipsis
    case pencil
    case plusCircle
    case plusCircleFill
    case undo
    case redo
    case textFormatSize
    case textFormat
    case plusForwardSlashMinus
    case photoOnRectangleAngled
    case xMark
    case textBelowPhoto
    case infoCircle
    case squareTextSquare
    case eye
    case eyeSlash
    case ellipsisBubble
    case flag
    case lightbulbMin
    case ellipsisCircle
    case personCropCircleBadge
    case personCropCircle
    case bookmark
    case bookmarkFill
    case book
    case bookPages
    case map
    case mappin
    case mappinAndEllipse
    case squareAndArrowUp
    case diceFill
    case circleFill
    case bellFill
    case bellSlashFill
    case chatBubbleFilled
    case textBadgeStar
    case textPage
    case leave
    case gear
    case booksVertical
    case booksVerticalFill
    case creditCard
    case flask
    case gearShape
    case calendar
    case calendarExclamation
    case calendarCheckmark
    case share
    case infoCircleFill
    case trash
    case temporaryAccountIcon
    case tabsIcon
    case tabsIconBackground
    case add
    case closeButtonFill
    case appBadge
    case handRaisedFill
    case textJustify
    case lifePreserver
    case questionMarkBubble
    case lock
    case rectangle3
    case clockBadgeX
    case bubbleRightFill
    case globeAmericas
    case lineDiagonalArrow
    case filterLineHorizontalDecrease
    case flameFill
    case trophy
    case bookPagesFill
    case conversationExclamationmark
    case appGiftFill
    case widgetAdd
    case testTubeFill
    case clock
    case clockFill
    case calendarBadgeClock
    case gameControllerFill
    case medal
    case medalStar
    case flagPatternCheckered
    case house
    case sliderHorizontal3
    case clockArrowCounterclockwise
    case clockArrowTriangleheadCounterclockwiseRotate90
    case sparkles
    case xmarkCircle
    case docText
    case docOnDoc
    case chevronUpChevronDown
    case listBulletRectanglePortrait
    case arrowClockwise
    case wrenchAdjustable
    case squareGrid2x2
    case globe
    case newspaper
    case person2Fill
    case arrowTurnDownRight
    case handThumbsUp
    case handThumbsUpFill
    case handThumbsDown
    case handThumbsDownFill

    public var name: String? {
        switch self {
        case .closeCircleFill:
            "xmark.circle.fill"
        case .magnifyingGlass:
            "magnifyingglass"
        default:
            nil
        }
    }

    public static func `for`(
        symbol: WMFSFSymbolIcon,
        font: WMFFont = .subheadline,
        compatibleWith traitCollection: UITraitCollection = WMFAppEnvironment.current.traitCollection,
        paletteColors: [UIColor]? = nil
    ) -> UIImage? {

        let font = WMFFont.for(font, compatibleWith: traitCollection)
        let configuration = UIImage.SymbolConfiguration(font: font)

        var image: UIImage?
        switch symbol {
        case .arrowUpForward:
            image = UIImage(systemName: "arrow.up.forward.app", withConfiguration: configuration)
        case .checkmark:
            image = UIImage(systemName: "checkmark", withConfiguration: configuration)
        case .checkmarkCircleFill:
            image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: configuration)
        case .checkmarkSquareFill:
            image = UIImage(systemName: "checkmark.square.fill", withConfiguration: configuration)
        case .square:
            image = UIImage(systemName: "square", withConfiguration: configuration)
        case .star:
            image = UIImage(systemName: "star", withConfiguration: configuration)
        case .starFill:
            image = UIImage(systemName: "star.fill", withConfiguration: configuration)
        case .starCircleFill:
            image = UIImage(systemName: "star.circle.fill", withConfiguration: configuration)
        case .person:
            image = UIImage(systemName: "person", withConfiguration: configuration)
        case .personFilled:
            image = UIImage(systemName: "person.fill", withConfiguration: configuration)
        case .personFilledbadgeMinus:
            image = UIImage(systemName: "person.fill.badge.minus", withConfiguration: configuration)
        case .starLeadingHalfFilled:
            image = UIImage(systemName: "star.leadinghalf.filled", withConfiguration: configuration)
        case .heart:
            image = UIImage(systemName: "heart", withConfiguration: configuration)
        case .conversation:
            image = UIImage(systemName: "bubble.left.and.bubble.right", withConfiguration: configuration)
        case .quoteOpening:
            image = UIImage(systemName: "quote.opening", withConfiguration: configuration)
        case .link:
            image = UIImage(systemName: "link", withConfiguration: configuration)
        case .curlybraces:
            image = UIImage(systemName: "curlybraces", withConfiguration: configuration)
        case .photo:
            image = UIImage(systemName: "photo", withConfiguration: configuration)
        case .addPhoto:
            image = UIImage(systemName: "photo.badge.plus", withConfiguration: configuration)
        case .docTextMagnifyingGlass:
            image = UIImage(systemName: "doc.text.magnifyingglass", withConfiguration: configuration)
        case .magnifyingGlass:
            image = UIImage(systemName: symbol.name ?? "magnifyingglass", withConfiguration: configuration)
        case .listBullet:
            image = UIImage(systemName: "list.bullet", withConfiguration: configuration)
        case .listNumber:
            image = UIImage(systemName: "list.number", withConfiguration: configuration)
        case .increaseIndent:
            image = UIImage(systemName: "increase.indent", withConfiguration: configuration)?.imageFlippedForRightToLeftLayoutDirection()
        case .decreaseIndent:
            image = UIImage(systemName: "decrease.indent", withConfiguration: configuration)?.imageFlippedForRightToLeftLayoutDirection()
        case .chevronUp:
            image = UIImage(systemName: "chevron.up", withConfiguration: configuration)
        case .chevronDown:
            image = UIImage(systemName: "chevron.down", withConfiguration: configuration)
        case .chevronBackward:
            image = UIImage(systemName: "chevron.backward", withConfiguration: configuration)
        case .chevronForward:
            image = UIImage(systemName: "chevron.forward", withConfiguration: configuration)
        case .bold:
            image = UIImage(systemName: "bold", withConfiguration: configuration)
        case .italic:
            image = UIImage(systemName: "italic", withConfiguration: configuration)
        case .exclamationMarkCircle:
            image = UIImage(systemName: "exclamationmark.circle", withConfiguration: configuration)
        case .exclamationMarkCircleFill:
            image = UIImage(systemName: "exclamationmark.circle.fill", withConfiguration: configuration)
        case .exclamationMarkTriangle:
            image = UIImage(systemName: "exclamationmark.triangle", withConfiguration: configuration)
        case .exclamationMarkTriangleFill:
            image = UIImage(systemName: "exclamationmark.triangle.fill", withConfiguration: configuration)
        case .textFormatSuperscript:
            image = UIImage(systemName: "textformat.superscript", withConfiguration: configuration)
        case .textFormatSubscript:
            image = UIImage(systemName: "textformat.subscript", withConfiguration: configuration)
        case .underline:
            image = UIImage(systemName: "underline", withConfiguration: configuration)
        case .strikethrough:
            image = UIImage(systemName: "strikethrough", withConfiguration: configuration)
        case .multiplyCircleFill:
            image = UIImage(systemName: "multiply.circle.fill", withConfiguration: configuration)
        case .chevronRightCircle:
            image = UIImage(systemName: "chevron.right.circle.fill", withConfiguration: configuration)?.imageFlippedForRightToLeftLayoutDirection()
        case .close:
            image = UIImage(systemName: "multiply", withConfiguration: configuration)
        case .closeCircleFill:
            image = UIImage(systemName: "xmark.circle.fill", withConfiguration: configuration)
        case .ellipsis:
            image = UIImage(systemName: "ellipsis", withConfiguration: configuration)
        case .pencil:
            image = UIImage(systemName: "pencil", withConfiguration: configuration)
        case .plusCircle:
            image = UIImage(systemName: "plus.circle", withConfiguration: configuration)
        case .plusCircleFill:
            image = UIImage(systemName: "plus.circle.fill", withConfiguration: configuration)
        case .undo:
            image = UIImage(systemName: "arrow.uturn.backward", withConfiguration: configuration)
        case .redo:
            image = UIImage(systemName: "arrow.uturn.forward", withConfiguration: configuration)
        case .textFormatSize:
            image = UIImage(systemName: "textformat.size", withConfiguration: configuration)
        case .textFormat:
            image = UIImage(systemName: "textformat", withConfiguration: configuration)
        case .plusForwardSlashMinus:
            image = UIImage(systemName: "plus.forwardslash.minus", withConfiguration: configuration)
        case .photoOnRectangleAngled:
            image = UIImage(systemName: "photo.on.rectangle.angled", withConfiguration: configuration)
        case .xMark:
            image = UIImage(systemName: "xmark", withConfiguration: configuration)
        case .textBelowPhoto:
            image = UIImage(systemName: "text.below.photo", withConfiguration: configuration)?.imageFlippedForRightToLeftLayoutDirection()
        case .infoCircle:
            image = UIImage(systemName: "info.circle", withConfiguration: configuration)
        case .squareTextSquare:
            image = UIImage(systemName: "square.text.square", withConfiguration: configuration)
        case .eye:
            image = UIImage(systemName: "eye", withConfiguration: configuration)
        case .eyeSlash:
            image = UIImage(systemName: "eye.slash", withConfiguration: configuration)
        case .ellipsisBubble:
            image = UIImage(systemName: "ellipsis.bubble", withConfiguration: configuration)
        case .flag:
            image = UIImage(systemName: "flag", withConfiguration: configuration)
        case .lightbulbMin:
            image = UIImage(systemName: "lightbulb.min", withConfiguration: configuration)
        case .ellipsisCircle:
            image = UIImage(systemName: "ellipsis.circle", withConfiguration: configuration)
        case .personCropCircleBadge:
            image = UIImage(systemName: "person.crop.circle.badge", withConfiguration: configuration)
        case .personCropCircle:
            image = UIImage(systemName: "person.crop.circle", withConfiguration: configuration)
        case .bookmark:
            image = UIImage(systemName: "bookmark", withConfiguration: configuration)
        case .bookmarkFill:
            image = UIImage(systemName: "bookmark.fill", withConfiguration: configuration)
        case .book:
            image = UIImage(systemName: "book", withConfiguration: configuration)
        case .bookPages:
            image = UIImage(systemName: "book.pages", withConfiguration: configuration)
        case .conversationExclamationmark:
            image = UIImage(systemName: "bubble.left.and.exclamationmark.bubble.right", withConfiguration: configuration)
        case .bookPagesFill:
            image = UIImage(systemName: "book.pages.fill", withConfiguration: configuration)
        case .map:
            image = UIImage(systemName: "map", withConfiguration: configuration)
        case .mappin:
            image = UIImage(systemName: "mappin", withConfiguration: configuration)
        case .mappinAndEllipse:
            image = UIImage(systemName: "mappin.and.ellipse", withConfiguration: configuration)
        case .squareAndArrowUp:
            image = UIImage(systemName: "square.and.arrow.up", withConfiguration: configuration)
        case .circleFill:
            image = UIImage(systemName: "circle.fill", withConfiguration: configuration)
        case .bellFill:
            image = UIImage(systemName: "bell.fill", withConfiguration: configuration)
        case .bellSlashFill:
            image = UIImage(systemName: "bell.slash.fill", withConfiguration: configuration)
        case .chatBubbleFilled:
            image = UIImage(systemName: "bubble.fill", withConfiguration: configuration)
        case .textBadgeStar:
            image = UIImage(systemName: "text.badge.star", withConfiguration: configuration)
        case .leave:
            image = UIImage(systemName: "rectangle.portrait.and.arrow.right", withConfiguration: configuration)
        case .gear:
            image = UIImage(systemName: "gear", withConfiguration: configuration)
        case .booksVertical:
            image = UIImage(systemName: "books.vertical", withConfiguration: configuration)
        case .booksVerticalFill:
            image = UIImage(systemName: "books.vertical.fill", withConfiguration: configuration)
        case .creditCard:
            image = UIImage(systemName: "creditcard", withConfiguration: configuration)
        case .flask:
            image = UIImage(systemName: "flask", withConfiguration: configuration)
        case .gearShape:
            image = UIImage(systemName: "gearshape", withConfiguration: configuration)
        case .heartFilled:
            image = UIImage(systemName: "heart.fill", withConfiguration: configuration)
        case .calendar:
            image = UIImage(systemName: "calendar", withConfiguration: configuration)
        case .calendarExclamation:
            image = UIImage(systemName: "calendar.badge.exclamationmark", withConfiguration: configuration)
        case .calendarCheckmark:
            image = UIImage(systemName: "calendar.badge.checkmark", withConfiguration: configuration)
        case .share:
            image = UIImage(systemName: "square.and.arrow.up", withConfiguration: configuration)
        case .infoCircleFill:
            image = UIImage(systemName: "info.circle.fill", withConfiguration: configuration)
        case .trash:
            image = UIImage(systemName: "trash", withConfiguration: configuration)
        case .temporaryAccountIcon:
            image = UIImage(systemName: "person.crop.circle.badge.xmark", withConfiguration: configuration)
        case .tabsIcon:
            image = UIImage(systemName: "square.on.square", withConfiguration: configuration)
        case .tabsIconBackground:
            image = UIImage(systemName: "plus.square.on.square", withConfiguration: configuration)
        case .add:
            image = UIImage(systemName: "plus", withConfiguration: configuration)
        case .closeButtonFill:
            image = UIImage(systemName: "x.circle.fill", withConfiguration: configuration)
        case .appBadge:
            image = UIImage(systemName: "app.badge", withConfiguration: configuration)
        case .handRaisedFill:
            image = UIImage(systemName: "hand.raised.fill", withConfiguration: configuration)
        case .textJustify:
            image = UIImage(systemName: "text.justify", withConfiguration: configuration)
        case .lifePreserver:
            image = UIImage(systemName: "lifepreserver", withConfiguration: configuration)
        case .questionMarkBubble:
            image = UIImage(systemName: "questionmark.bubble", withConfiguration: configuration)
        case .lock:
            image = UIImage(systemName: "lock", withConfiguration: configuration)
        case .rectangle3:
            image = UIImage(systemName: "rectangle.3.group", withConfiguration: configuration)
        case .clockBadgeX:
            image = UIImage(systemName: "clock.badge.xmark", withConfiguration: configuration)
        case .textPage:
            image = UIImage(systemName: "text.page", withConfiguration: configuration)
        case .bubbleRightFill:
            image = UIImage(systemName: "bubble.right.fill", withConfiguration: configuration)?.imageFlippedForRightToLeftLayoutDirection()
        case .globeAmericas:
            image = UIImage(systemName: "globe.americas.fill", withConfiguration: configuration)
        case .lineDiagonalArrow:
            image = UIImage(systemName: "line.diagonal.arrow", withConfiguration: configuration)
        case .filterLineHorizontalDecrease:
            image = UIImage(systemName: "line.3.horizontal.decrease", withConfiguration: configuration)
        case .flameFill:
            image = UIImage(systemName: "flame.fill", withConfiguration: configuration)
        case .trophy:
            image = UIImage(systemName: "trophy", withConfiguration: configuration)
        case .diceFill:
            image = UIImage(systemName: "dice.fill", withConfiguration: configuration)
        case .appGiftFill:
            image = UIImage(systemName: "app.gift.fill", withConfiguration: configuration)
        case .widgetAdd:
            image = UIImage(systemName: "widget.small.badge.plus", withConfiguration: configuration)
        case .testTubeFill:
            image = UIImage(systemName: "testtube.2", withConfiguration: configuration)
        case .clock:
            image = UIImage(systemName: "clock", withConfiguration: configuration)
        case .clockFill:
            image = UIImage(systemName: "clock.fill", withConfiguration: configuration)
        case .calendarBadgeClock:
            image = UIImage(systemName: "calendar.badge.clock", withConfiguration: configuration)
        case .gameControllerFill:
            image = UIImage(systemName: "gamecontroller.fill", withConfiguration: configuration)
        case .medal:
            image = UIImage(systemName: "medal", withConfiguration: configuration)
        case .medalStar:
            image = UIImage(systemName: "medal.star", withConfiguration: configuration)
        case .flagPatternCheckered:
            image = UIImage(systemName: "flag.pattern.checkered", withConfiguration: configuration)
        case .house:
            image = UIImage(systemName: "house", withConfiguration: configuration)
        case .sliderHorizontal3:
            image = UIImage(systemName: "slider.horizontal.3", withConfiguration: configuration)
        case .clockArrowCounterclockwise:
            image = UIImage(systemName: "clock.arrow.trianglehead.2.counterclockwise.rotate.90", withConfiguration: configuration)
        case .clockArrowTriangleheadCounterclockwiseRotate90:
            // The trianglehead symbol ships with iOS 18. Older systems get the closest symbol.
            if #available(iOS 18, *) {
                image = UIImage(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90", withConfiguration: configuration)
            } else {
                image = UIImage(systemName: "clock.arrow.circlepath", withConfiguration: configuration)
            }
        case .starSquare:
            image = UIImage(systemName: "star.square.on.square", withConfiguration: configuration)
        case .sparkles:
            image = UIImage(systemName: "sparkles", withConfiguration: configuration)
        case .xmarkCircle:
            image = UIImage(systemName: "xmark.circle", withConfiguration: configuration)
        case .docText:
            image = UIImage(systemName: "doc.text", withConfiguration: configuration)
        case .docOnDoc:
            image = UIImage(systemName: "doc.on.doc", withConfiguration: configuration)
        case .chevronUpChevronDown:
            image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: configuration)
        case .listBulletRectanglePortrait:
            image = UIImage(systemName: "list.bullet.rectangle.portrait", withConfiguration: configuration)
        case .arrowClockwise:
            image = UIImage(systemName: "arrow.clockwise", withConfiguration: configuration)
        case .wrenchAdjustable:
            image = UIImage(systemName: "wrench.adjustable", withConfiguration: configuration)
        case .squareGrid2x2:
            image = UIImage(systemName: "square.grid.2x2", withConfiguration: configuration)
        case .globe:
            image = UIImage(systemName: "globe", withConfiguration: configuration)
        case .squareSplit:
            image = UIImage(systemName: "square.split.2x1", withConfiguration: configuration)
        case .newspaper:
            image = UIImage(systemName: "newspaper", withConfiguration: configuration)
        case .person2Fill:
            image = UIImage(systemName: "person.2.fill", withConfiguration: configuration)
        case .arrowTurnDownRight:
            image = UIImage(systemName: "arrow.turn.down.right", withConfiguration: configuration)
        case .handThumbsUp:
            image = UIImage(systemName: "hand.thumbsup", withConfiguration: configuration)
        case .handThumbsUpFill:
            image = UIImage(systemName: "hand.thumbsup.fill", withConfiguration: configuration)
        case .handThumbsDown:
            image = UIImage(systemName: "hand.thumbsdown", withConfiguration: configuration)
        case .handThumbsDownFill:
            image = UIImage(systemName: "hand.thumbsdown.fill", withConfiguration: configuration)
        }
        
        image = image?.withRenderingMode(.alwaysTemplate)
        if let paletteColors {
            let paletteSymbolConfiguration = UIImage.SymbolConfiguration(paletteColors: paletteColors)
            image = image?.applyingSymbolConfiguration(paletteSymbolConfiguration)
        }

        return image
    }
}

// MARK: - Trait cap for SF Symbols

extension UITraitCollection {

    static var wmfCappedForSFSymbols: UITraitCollection {
        let current = WMFAppEnvironment.current.traitCollection

        let cappedCategory: UIContentSizeCategory = {
            switch current.preferredContentSizeCategory {
            case .extraSmall,
                 .small,
                 .medium,
                 .large,
                 .extraLarge:
                return current.preferredContentSizeCategory

            default:
                return .extraLarge
            }
        }()

        return UITraitCollection(preferredContentSizeCategory: cappedCategory)
    }
}
