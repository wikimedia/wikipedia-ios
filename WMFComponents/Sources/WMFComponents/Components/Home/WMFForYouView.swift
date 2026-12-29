import SwiftUI
import WMFData

// MARK: - Card Variant

private enum WMFForYouCardVariant {
    case balanced       // variant 1: image bg + extract (index 0, 3)
    case imageFocused   // variant 2: image bg + description only (index 1)
    case textFocused    // variant 3: no image + color bg + mini card (index 2)

    static func variant(for index: Int) -> WMFForYouCardVariant {
        switch index % 4 {
        case 0, 3: return .balanced
        case 1:    return .imageFocused
        case 2:    return .textFocused
        default:   return .balanced
        }
    }

    /// The design a card shows. A card whose design needs an image falls back to the text-focused
    /// design when its article has none.
    ///
    /// This reads `imageAvailability` rather than `uiImage`, because `uiImage` is nil for every
    /// card until its download finishes. Checking `uiImage` made every image card start as a text
    /// card and then change design mid-swipe. Only a genuinely missing or failed image falls back.
    static func effective(_ variant: WMFForYouCardVariant, imageAvailability: WMFForYouArticleCardViewModel.ImageAvailability) -> WMFForYouCardVariant {
        if variant != .textFocused && imageAvailability == .unavailable {
            return .textFocused
        }
        return variant
    }

    static let textFocusedBackgrounds: [Color] = [
        Color(uiColor: WMFColor.purple800),
        Color(uiColor: WMFColor.pink800),
        Color(uiColor: WMFColor.orange800)
    ]
}

// MARK: - Card Metrics

/// Where the page dots sit, and how much room a card must leave clear beneath its content.
public enum WMFForYouCardMetrics {

    static let tabBarHeight: CGFloat = 49
    static let dotsBottomGap: CGFloat = 12
    static let dotsVerticalPadding: CGFloat = 20
    static let dotDiameter: CGFloat = 8
    static let miniCardImageSide: CGFloat = 56

    /// How far above the text the gradient starts to appear. The rise finishes at the first line,
    /// thus every line of text sits on the full strength of the gradient.
    static let gradientFadeHeight: CGFloat = 25

    /// The smallest space between the header bar and the content of a card.
    nonisolated static let contentTopGap: CGFloat = 24

    static func dotsBottomInset(safeAreaBottom: CGFloat) -> CGFloat {
        safeAreaBottom + tabBarHeight + dotsBottomGap
    }

    static func contentBottomInset(safeAreaBottom: CGFloat) -> CGFloat {
        dotsBottomInset(safeAreaBottom: safeAreaBottom) + dotsVerticalPadding + dotDiameter + dotsVerticalPadding
    }

    @MainActor
    static var windowSafeAreaBottom: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .windows
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.bottom ?? 0
    }

    /// The larger of the window's left and right safe area insets: the Dynamic Island or the
    /// rounded corners of a phone in landscape, zero in portrait.
    @MainActor
    static var windowSafeAreaHorizontal: CGFloat {
        let insets = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .windows
            .first(where: \.isKeyWindow)?
            .safeAreaInsets
        return max(insets?.left ?? 0, insets?.right ?? 0)
    }

    // The inset and edge helpers are `nonisolated`: the page reads them in `visualEffect`
    // closures, which run off the main actor.

    nonisolated static func contentTopInset(headerBottom: CGFloat, cardTop: CGFloat) -> CGFloat {
        max(contentTopGap, headerBottom - cardTop + contentTopGap)
    }

    /// The top inset of a settled page. Pages fill the screen, so a settled page's top is the top
    /// of the screen. Cards that lay out to fit the space between the header and the tab bar size
    /// themselves from this rather than from the live inset, which grows as the page scrolls away
    /// and would squeeze their content mid-scroll.
    nonisolated static func restingContentTopInset(headerBottom: CGFloat) -> CGFloat {
        contentTopInset(headerBottom: headerBottom, cardTop: 0)
    }

    /// How far a page moves from its resting place before its top edge is fully drawn.
    nonisolated static let pageEdgeFadeDistance: CGFloat = 60

    nonisolated static func pageEdgeOpacity(cardTop: CGFloat) -> Double {
        Double(min(1, abs(cardTop) / pageEdgeFadeDistance))
    }
}

// MARK: - Content Below Header

/// Keeps a card's content clear of the floating header while its page scrolls, without squeezing it.
///
/// The content is laid out once, between the resting top inset and its own bottom inset, and fills
/// the page. While the page scrolls, it is drawn moved by however far the live inset has grown past
/// the resting one, so it stays below the header as the page slides under it. `visualEffect`
/// changes only the drawing, so the layout, and the background put after this, stay with the page.
/// It also reads the page's position itself, so the card's `body` does not run on every scroll frame.
///
/// The moved content can draw past the page's edges, so the page must be clipped after this.
private struct WMFForYouContentBelowHeaderModifier: ViewModifier {
    let headerBottom: CGFloat
    let alignment: Alignment
    let isActive: Bool

    func body(content: Content) -> some View {
        let headerBottom = headerBottom
        let isActive = isActive
        let restingTopInset = WMFForYouCardMetrics.restingContentTopInset(headerBottom: headerBottom)
        content
            .padding(.top, restingTopInset)
            // The zero minimums keep the frame at the page's size when the content is taller, as a
            // fixed frame does: the content overflows around `alignment` and the parent never
            // sees a frame taller than the page.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: alignment)
            .visualEffect { content, proxy in
                guard isActive else { return content.offset(y: 0) }
                let liveTopInset = WMFForYouCardMetrics.contentTopInset(
                    headerBottom: headerBottom,
                    cardTop: proxy.frame(in: .global).minY
                )
                return content.offset(y: liveTopInset - restingTopInset)
            }
    }
}

// MARK: - Page Edge

/// A dark line and a short shadow along the top of a page, so two pages of the same flat color
/// read as two pages while one slides over the other. It is drawn inside the page, so it shows
/// whichever of the two pages is on top, and it fades out as the page settles, where its top is
/// the top of the screen.
private struct WMFForYouPageEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color(uiColor: WMFColor.black).opacity(0.35))
                    .frame(height: 1)
                LinearGradient(
                    colors: [Color(uiColor: WMFColor.black).opacity(0.25), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 24)
            }
            // The edge sits at the top of the page, so its own top is the page's top.
            .visualEffect { edge, proxy in
                edge.opacity(WMFForYouCardMetrics.pageEdgeOpacity(cardTop: proxy.frame(in: .global).minY))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Lays the content out below the header of a settled page, fills the page with it, and keeps
    /// it below the header while the page scrolls. `alignment` places the content in the page.
    /// Clip the page after this. With `isActive` false the content keeps the same layout and
    /// moves with the page, so a view can switch without changing identity.
    func forYouContentBelowHeader(headerBottom: CGFloat, alignment: Alignment, isActive: Bool = true) -> some View {
        modifier(WMFForYouContentBelowHeaderModifier(headerBottom: headerBottom, alignment: alignment, isActive: isActive))
    }

    /// Marks the top edge of a flat-colored For You page while it scrolls.
    func forYouPageEdge() -> some View {
        modifier(WMFForYouPageEdgeModifier())
    }
}

// MARK: - Swipe Onboarding

/// How long the swipe-up hint stays on screen, and how long its fade out takes.
private enum WMFForYouSwipeOnboardingMetrics {
    static let displayDuration: Duration = .seconds(2)
    static let fadeOutDuration: TimeInterval = 0.3
}

// MARK: - Feed visibility

extension WMFForYouViewModel {

    /// The modules the feed can show, each with the cards the user has not hidden. A module whose
    /// cards are all hidden does not appear. The Places of interest location prompt and the Games
    /// card are pages with no article cards.
    ///
    /// This is the one definition of what the feed shows. `WMFForYouView` builds its pages from
    /// it, and `WMFHomeView` reads `isFeedHiddenBySettings` to decide between the feed chrome and
    /// the settings empty state, so the two can never disagree about whether the feed is empty.
    var visibleArticlesByPage: [(page: WMFForYouPageViewModel, articles: [WMFForYouArticleCardViewModel])] {
        pages.compactMap { page in
            guard isShown(page) else { return nil }
            // The Places prompt and the Games card are not article cards: their list is empty.
            return (page, page.articleViewModels.filter { !hiddenCardKeys.contains($0.cardUniqueKey) })
        }
    }

    /// True when the feed has nothing to show: every module is off, hidden, or fully hidden
    /// card by card.
    var isFeedEmpty: Bool {
        visibleArticlesByPage.isEmpty
    }

    /// True only when content exists but the reader has turned it all off or hidden it. This is the
    /// case the settings empty state belongs to.
    ///
    /// A reader with no personalized content yet also has no visible pages, but wants different
    /// copy: `WMFForYouView` shows the end of feed card's `.emptyFeed` variant for that. So that
    /// case must reach the feed rather than be caught by the empty state above it.
    var isFeedHiddenBySettings: Bool {
        !pages.isEmpty && isFeedEmpty
    }
}

// MARK: - For You Feed View

public struct WMFForYouView: View {

    @ObservedObject public var viewModel: WMFForYouViewModel
    @ObservedObject var appEnvironment = WMFAppEnvironment.current

    var theme: WMFTheme { appEnvironment.theme }

    @State private var hasReportedCurrentDrag = false

    /// The module on screen. Mirrored to the view model, which outlives this view.
    @State private var currentModuleID: UUID?

    /// Whether the one-time swipe-up hint is on screen.
    @State private var isShowingSwipeOnboarding = false

    /// Set to +1 or -1 when the swipe that dismissed the hint was horizontal. The module on screen
    /// watches it and moves its carousel one card, so a horizontal first swipe browses cards the
    /// way it would without the hint. It changes at most once: the hint is shown at most once.
    @State private var swipeOnboardingCardStep = 0

    /// The card VoiceOver is reading. Set when a module action moves the feed, so focus follows the
    /// scroll instead of staying on the card the user left behind.
    @AccessibilityFocusState private var focusedCardKey: String?

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning

    /// Decides which horizontal direction is "next card". The carousels follow the app's layout
    /// direction (the per-card layout direction is applied inside each card, not to the scroll),
    /// so in a right-to-left app the next card is revealed by a swipe to the right.
    @Environment(\.layoutDirection) private var layoutDirection

    let scrollToTopRequestID: Int

    /// Identifies the copy of the first module that sits after the end of feed card. A swipe up
    /// from the end lands here, and the feed then hands over to the real first module.
    private static let loopPageID = UUID()

    public init(viewModel: WMFForYouViewModel, scrollToTopRequestID: Int = 0) {
        self.viewModel = viewModel
        self.scrollToTopRequestID = scrollToTopRequestID
    }

    private struct VisiblePage: Identifiable {
        let page: WMFForYouPageViewModel
        let articles: [WMFForYouArticleCardViewModel]
        var id: UUID { page.id }
    }
    
    private var visiblePages: [VisiblePage] {
        viewModel.visibleArticlesByPage.map { VisiblePage(page: $0.page, articles: $0.articles) }
    }

    /// Every stop of the vertical paging stack, in order: the module pages, then the end of feed card.
    private var scrollableIDs: [UUID] {
        visiblePages.map(\.id) + [viewModel.endOfFeedViewModel.id]
    }

    /// The module that fills the screen. A lazy stack also builds the modules near it, thus only the scroll gives the correct answer.
    ///
    /// Nil while the end of feed card is on screen: falling back to the first page there would mark
    /// it `isOnScreen` and log a false impression for a card the user is not looking at.
    private var moduleOnScreen: VisiblePage? {
        if let currentModuleID {
            if currentModuleID == viewModel.endOfFeedViewModel.id { return nil }
            if let page = visiblePages.first(where: { $0.id == currentModuleID }) { return page }
        }
        return visiblePages.first
    }

    /// Puts the user back on the module they looked at last.
    ///
    /// The module must still be in the feed: the user can hide a module, or hide all the cards of a
    /// module, while the view is away. The end of feed card is always in the feed, so it always
    /// restores.
    private func restoreModulePosition() {
        guard let lastViewedModuleID = viewModel.lastViewedModuleID,
              lastViewedModuleID == viewModel.endOfFeedViewModel.id || visiblePages.contains(where: { $0.id == lastViewedModuleID }) else { return }

        currentModuleID = lastViewedModuleID
    }

    /// Moves the feed one page up or down, the way a vertical swipe does for a sighted user. The
    /// end of feed card counts as the last page, so VoiceOver can reach it and leave it.
    ///
    /// VoiceOver spends its left/right flicks on the cards inside a module, so without this there is
    /// no gesture left to reach the next module.
    private func moveModule(by offset: Int) {
        let ids = scrollableIDs
        guard let currentID = currentModuleID ?? ids.first,
              let index = ids.firstIndex(of: currentID) else { return }

        let targetIndex = index + offset
        guard ids.indices.contains(targetIndex) else { return }

        let targetID = ids[targetIndex]
        withAnimation {
            currentModuleID = targetID
        }

        // The stack builds modules lazily, so the target's cards cannot take focus until the scroll
        // has settled. Without this hop VoiceOver keeps reading the card the user just left. The
        // end of feed card has no carousel, so it needs no hop.
        guard let targetPage = visiblePages.first(where: { $0.id == targetID }),
              let focusKey = accessibilityFocusKey(of: targetPage) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            focusedCardKey = focusKey
        }
    }

    private func scrollToFirstModule() {
        guard let firstModuleID = visiblePages.first?.id, currentModuleID != firstModuleID else { return }

        withAnimation {
            currentModuleID = firstModuleID
        }
    }

    // MARK: - Swipe Onboarding

    /// Shows the swipe-up hint once, over the first module of a first-time reader.
    ///
    /// The seen flag is written the moment the hint appears, so the reader never sees it a second
    /// time, not even when the app dies while the hint is up.
    private func presentSwipeOnboardingIfNeeded() {
        // A VoiceOver reader moves between modules with the accessibility actions and the
        // three-finger swipe, so a swipe-up hint would point them at the wrong gesture. Skip
        // without writing the seen flag: a reader who later turns VoiceOver off still gets the hint.
        guard !isVoiceOverRunning,
              visiblePages.count > 1,
              !WMFHomeDataController.shared.hasSeenForYouSwipeOnboarding() else { return }

        WMFHomeDataController.shared.setHasSeenForYouSwipeOnboarding(true)
        isShowingSwipeOnboarding = true

        Task { @MainActor in
            try? await Task.sleep(for: WMFForYouSwipeOnboardingMetrics.displayDuration)
            dismissSwipeOnboarding()
        }
    }

    /// A no-op once the hint is gone, so the two-second timer and a swipe cannot both act.
    private func dismissSwipeOnboarding() {
        guard isShowingSwipeOnboarding else { return }
        withAnimation(.easeOut(duration: WMFForYouSwipeOnboardingMetrics.fadeOutDuration)) {
            isShowingSwipeOnboarding = false
        }
    }

    /// Sits over the whole feed and takes the first touch itself. A swipe up fades the hint out and
    /// moves the feed to the next module, so the reader's first swipe does what the image promised.
    ///
    /// Taking the touch instead of letting it through also keeps the scroll view from paging at
    /// the same time, which would move the feed two modules for one swipe.
    ///
    /// The background is a full-screen dimming layer: black at partial opacity over the card, the
    /// way the system dims content behind an alert. No blur, so the card stays recognisable.
    private var swipeOnboardingOverlay: some View {
        ZStack {
            Rectangle()
                .fill(Color(uiColor: WMFColor.black).opacity(0.42))
                .ignoresSafeArea()
            Image("swipe_gestures", bundle: .module)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    // `onChanged` fires for every movement of the finger; the guard makes
                    // the dismissal and the navigation happen once.
                    guard isShowingSwipeOnboarding else { return }
                    let translation = value.translation
                    dismissSwipeOnboarding()

                    // The dominant axis decides what the swipe meant. Without this, a card
                    // swipe with a few points of upward drift would move the feed a module.
                    if abs(translation.height) >= abs(translation.width) {
                        if translation.height < 0 {
                            moveModule(by: 1)
                        }
                        // A downward swipe only dismisses: above the first module there is nothing.
                    } else {
                        let isNextCard = layoutDirection == .rightToLeft
                            ? translation.width > 0
                            : translation.width < 0
                        swipeOnboardingCardStep = isNextCard ? 1 : -1
                    }
                }
        )
        .onTapGesture { dismissSwipeOnboarding() }
        .transition(.opacity)
        .accessibilityHidden(true)
    }

    public var body: some View {
        if visiblePages.isEmpty {
            if viewModel.pages.isEmpty {
                // Nothing to show at all: no interests, no reading history, and no random article
                // (its fetch failed). The end of feed card doubles as the empty state. When
                // content exists but every module is off or every card is hidden,
                // `WMFHomeView` shows the settings empty state instead and this view is not built;
                // the branch below remains as a fallback for any other caller.
                GeometryReader { geometry in
                    ScrollView {
                        endOfFeedPage
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onAppear { viewModel.endOfFeedViewModel.reportShownIfNeeded() }
                }
                .ignoresSafeArea()
            } else {
                emptyState
                    .onAppear {
                        viewModel.onEmptyViewAppearance?()
                    }
            }
        } else {
            GeometryReader { geometry in
                scrollView(geometry: geometry)
            }
            .ignoresSafeArea()
        }
    }

    /// One page of the vertical stack.
    ///
    /// `isCopy` marks the duplicate of the first module that follows the end of feed card. It is on
    /// screen only for the length of one swipe, so it remembers nothing and logs nothing: the real
    /// module it hands over to does both.
    @ViewBuilder
    private func modulePage(_ visiblePage: VisiblePage, index: Int, geometry: GeometryProxy, isCopy: Bool = false) -> some View {
        switch visiblePage.page.content {
        case .articles:
            articlePage(visiblePage, index: index, geometry: geometry, isCopy: isCopy)
        case .locationPrompt(let locationPrompt):
            WMFForYouPlacesPromptView(
                viewModel: locationPrompt,
                theme: .forYou,
                isOnScreen: isCopy ? false : visiblePage.id == moduleOnScreen?.id,
                onTapGoToPlaces: { viewModel.onTapGoToPlaces?() },
                onShow: { if !isCopy { viewModel.onShowPlacesPrompt?() } },
                focusedKey: $focusedCardKey
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
            .accessibilityActions {
                Button(WMFHomeLocalizedStrings.nextModule) { moveModule(by: 1) }
                if index > 0 {
                    Button(WMFHomeLocalizedStrings.previousModule) { moveModule(by: -1) }
                }
            }
        case .gamesTeaser(let gamesTeaser):
            WMFForYouGamesTeaserView(
                viewModel: gamesTeaser,
                isOnScreen: isCopy ? false : visiblePage.id == moduleOnScreen?.id,
                onShow: { if !isCopy { viewModel.onShowGamesTeaser?(gamesTeaser) } },
                focusedCardKey: $focusedCardKey,
                canGoToPreviousModule: index > 0,
                onGoToPreviousModule: { moveModule(by: -1) },
                onGoToNextModule: { moveModule(by: 1) }
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    /// The element that VoiceOver moves to when the feed moves to the page.
    private func accessibilityFocusKey(of visiblePage: VisiblePage) -> String? {
        switch visiblePage.page.content {
        case .articles:
            return visiblePage.articles.first?.cardUniqueKey
        case .locationPrompt:
            return WMFForYouPlacesPromptView.accessibilityFocusKey
        case .gamesTeaser(let gamesTeaser):
            return gamesTeaser.cardUniqueKey
        }
    }

    private func articlePage(_ visiblePage: VisiblePage, index: Int, geometry: GeometryProxy, isCopy: Bool) -> some View {
        WMFForYouPageView(
            articleViewModels: visiblePage.articles,
            theme: theme,
            onHideModule: { viewModel.onHideModule?($0) },
            onHideCard: { viewModel.onHideCard?($0) },
            onCustomizeInterests: { viewModel.onCustomizeInterests?(.card($0)) },
            onTapCard: { viewModel.onTapCard?($0) },
            onSaveCard: { viewModel.onSaveCard?($0) },
            onShareCard: { viewModel.onShareCard?($0) },
            onUnsaveCard: { viewModel.onUnsaveCard?($0) },
            onShuffle: { viewModel.onShuffle?($0) },
            lastViewedCardKey: isCopy ? nil : viewModel.lastViewedCardKey,
            isOnScreen: isCopy ? false : visiblePage.id == moduleOnScreen?.id,
            onViewCard: { if !isCopy { viewModel.rememberViewedCard($0) } },
            onShowCard: { if !isCopy { viewModel.onShowCard?($0) } },
            focusedCardKey: $focusedCardKey,
            canGoToPreviousModule: index > 0,
            onGoToPreviousModule: { moveModule(by: -1) },
            onGoToNextModule: { moveModule(by: 1) },
            swipeOnboardingCardStep: swipeOnboardingCardStep
        )
        .frame(width: geometry.size.width, height: geometry.size.height)
    }

    @ViewBuilder
    private func scrollView(geometry: GeometryProxy) -> some View {
        ScrollViewReader { proxy in
            feedScrollView(geometry: geometry)
                // The Places of interest page joins or leaves the feed on screen when its nearby
                // search answers. The scroll view keeps its offset, so a page added or removed
                // before the reader's module would show them another module. Scroll back to their
                // module. `scrollTo` does not change `currentModuleID`, so nothing logs again.
                .onChange(of: scrollableIDs) { oldIDs, newIDs in
                    // A new feed changes every ID: `restoreModulePosition` handles that. A reader
                    // who has not scrolled yet stays at the top, on the new first page.
                    guard !Set(oldIDs).isDisjoint(with: newIDs),
                          let moduleID = currentModuleID,
                          moduleID != Self.loopPageID,
                          let oldIndex = oldIDs.firstIndex(of: moduleID) else { return }
                    guard let newIndex = newIDs.firstIndex(of: moduleID) else {
                        // The reader's module left the feed: show the module that takes its place.
                        currentModuleID = newIDs[min(oldIndex, newIDs.count - 1)]
                        return
                    }
                    if newIndex != oldIndex {
                        proxy.scrollTo(moduleID, anchor: .top)
                    }
                }
        }
    }

    @ViewBuilder
    private func feedScrollView(geometry: GeometryProxy) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(visiblePages.enumerated()), id: \.element.id) { index, visiblePage in
                    modulePage(visiblePage, index: index, geometry: geometry)
                }
                endOfFeedPage
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .id(viewModel.endOfFeedViewModel.id)
                if let firstPage = visiblePages.first {
                    // Swiping up from the end of feed card carries on forwards into this, rather
                    // than scrolling back up through the whole feed.
                    modulePage(firstPage, index: 0, geometry: geometry, isCopy: true)
                        .id(Self.loopPageID)
                        // VoiceOver reaches the modules through moveModule, which does not know
                        // about the copy, so it must not find duplicate cards here.
                        .accessibilityHidden(true)
                }
            }
            .scrollTargetLayout()
        }
        .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.feed)
        .scrollPosition(id: $currentModuleID)
        .onAppear {
            restoreModulePosition()
            presentSwipeOnboardingIfNeeded()
        }
        .onChange(of: currentModuleID) { _, moduleID in
            // The copy and the real first module look the same, so moving between them with no
            // animation is invisible, and the feed is back at the top ready to scroll down again.
            if moduleID == Self.loopPageID {
                if let firstID = visiblePages.first?.id {
                    currentModuleID = firstID
                }
                return
            }
            viewModel.rememberViewedModule(moduleID)
            if moduleID == viewModel.endOfFeedViewModel.id {
                viewModel.endOfFeedViewModel.reportShownIfNeeded()
            }
        }
        // The home view keeps this view when it swaps in a new feed (for example when the random
        // article arrives after the cached feed is shown), so `onAppear` does not run again. The
        // scroll view keeps its offset by page index, and a page added before the reader's module
        // would move them to a different one: read the position from the new view model instead.
        .onChange(of: ObjectIdentifier(viewModel)) { _, _ in
            restoreModulePosition()
        }
        .onChange(of: scrollToTopRequestID) { _, _ in
            scrollToFirstModule()
        }
        .scrollTargetBehavior(.paging)
        // VoiceOver's three-finger swipe. It only reaches the vertical scroll view when focus is not
        // inside a card's carousel, so the per-card actions below remain the dependable route.
        .accessibilityScrollAction { edge in
            switch edge {
            case .bottom:
                moveModule(by: 1)
            case .top:
                moveModule(by: -1)
            case .leading, .trailing:
                break
            }
        }
        .refreshable { await viewModel.onRefresh?() }
        .scrollBounceBehavior(.basedOnSize)
        // Observe so we can dismiss the reading list toast
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { _ in
                    guard !hasReportedCurrentDrag else { return }
                    hasReportedCurrentDrag = true
                    viewModel.onUserInteraction?()
                }
                .onEnded { _ in
                    hasReportedCurrentDrag = false
                }
        )
        .overlay {
            if isShowingSwipeOnboarding {
                swipeOnboardingOverlay
            }
        }
    }

    private var endOfFeedPage: some View {
        WMFForYouEndOfFeedCardView(viewModel: viewModel.endOfFeedViewModel, theme: .forYou)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        WMFHomeEmptyStateView(
            subtitle: viewModel.emptySubtitle,
            theme: .forYou,
            action: { viewModel.onCustomizeInterests?(.emptyFeed) }
        )
    }
}

// MARK: - Header Label View

private struct WMFForYouHeaderLabelView: View {
    let headerLabel: WMFForYouHeaderLabel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let symbol = headerLabel.symbol,
               let image = WMFSFSymbolIcon.for(symbol: symbol, font: .caption1) {
                Image(uiImage: image)
            }
            label
        }
        .foregroundStyle(Color(uiColor: WMFColor.white).opacity(0.8))
        .lineLimit(2)
        .minimumScaleFactor(0.35)
    }

    private var label: Text {
        let regularFont = Font(WMFFont.for(.caption1))
        let boldFont = Font(WMFFont.for(.boldCaption1))

        guard let highlight = headerLabel.highlight else {
            return Text(headerLabel.format).font(regularFont)
        }

        let placeholder = headerLabel.format.contains("%1$@") ? "%1$@" : "%@"
        let parts = headerLabel.format.components(separatedBy: placeholder)

        guard parts.count == 2 else {
            return Text(String.localizedStringWithFormat(headerLabel.format, highlight))
                .font(regularFont)
        }

        return Text(parts[0]).font(regularFont)
            + Text(highlight).font(boldFont)
            + Text(parts[1]).font(regularFont)
    }
}

// MARK: - Page View

private struct WMFForYouPageView: View {

    let articleViewModels: [WMFForYouArticleCardViewModel]
    let theme: WMFTheme
    let onHideModule: (WMFForYouArticleCardViewModel) -> Void
    let onHideCard: (WMFForYouArticleCardViewModel) -> Void
    let onCustomizeInterests: (WMFForYouArticleCardViewModel) -> Void
    let onTapCard: (WMFForYouArticleCardViewModel) -> Void
    let onSaveCard: (WMFForYouArticleCardViewModel) -> Void
    let onShareCard: (WMFForYouArticleCardViewModel) -> Void
    let onUnsaveCard: (WMFForYouArticleCardViewModel) -> Void
    let onShuffle: (WMFForYouArticleCardViewModel) -> Void
    /// The card the user looked at last, anywhere in the feed. It can be a card of a different
    /// module, in which case this carousel starts at its first card.
    let lastViewedCardKey: String?

    /// True when this module fills the screen.
    let isOnScreen: Bool

    /// Reports the card on screen, so the view model can put the user back here later.
    let onViewCard: (String?) -> Void

    /// Reports a card that the user really sees.
    let onShowCard: (WMFForYouArticleCardViewModel) -> Void

    /// Owned by the feed, so a module action can move VoiceOver onto the module it scrolled to.
    @AccessibilityFocusState.Binding var focusedCardKey: String?

    /// Offered only where there is somewhere to go, so the rotor does not list a dead action on the
    /// first and last modules. Last module will always allow for going up to the start again.
    let canGoToPreviousModule: Bool
    let onGoToPreviousModule: () -> Void
    let onGoToNextModule: () -> Void

    /// +1 or -1 when a horizontal swipe dismissed the swipe-up onboarding hint, so the module on
    /// screen moves its carousel one card. The hint's overlay takes the touch itself, thus the
    /// carousel never sees that swipe.
    let swipeOnboardingCardStep: Int

    /// Identified by `cardUniqueKey` rather than by position, so that a card keeps its identity when an
    /// earlier card in the carousel is hidden.
    @State private var currentPage: String?

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning

    /// `scrollPosition` only writes to `currentPage` once the user scrolls, so fall back to the
    /// first card to keep the page dots correct on first appearance.
    /// Also falls back when the card is gone: the Places of interest page keeps its identity when
    /// a reload gives it new cards.
    private var currentPageKey: String? {
        if let currentPage, articleViewModels.contains(where: { $0.cardUniqueKey == currentPage }) {
            return currentPage
        }
        return articleViewModels.first?.cardUniqueKey
    }

    /// Reports the card that the user sees, if this module is the module on the screen.
    private func reportCardOnScreen() {
        guard isOnScreen,
              let card = articleViewModels.first(where: { $0.cardUniqueKey == currentPageKey }) else { return }

        onShowCard(card)
    }

    /// Moves the carousel one card forward or back, the way a horizontal swipe does.
    private func moveCard(by offset: Int) {
        guard let currentKey = currentPageKey,
              let index = articleViewModels.firstIndex(where: { $0.cardUniqueKey == currentKey }) else { return }

        let targetIndex = index + offset
        guard articleViewModels.indices.contains(targetIndex) else { return }

        withAnimation {
            currentPage = articleViewModels[targetIndex].cardUniqueKey
        }
    }

    /// Read after the card's title, so someone swiping through a module knows where they are.
    ///
    /// Derived here rather than from `ForEach(Array(...enumerated()))`: enumerating makes each
    /// element a tuple, `scrollPosition` then fails to track the carousel, and the page dots stay
    /// on the first card. Counting the filtered array also keeps the total right when a card is
    /// hidden, which `cardIndex` does not.
    private func positionValue(for article: WMFForYouArticleCardViewModel) -> String {
        let position = (articleViewModels.firstIndex { $0.cardUniqueKey == article.cardUniqueKey } ?? 0) + 1
        return WMFHomeLocalizedStrings.cardPosition(position, of: articleViewModels.count)
    }

    /// A module with one card has nothing to page through, so it shows no page dots and its card
    /// reads no position. The Random article module always holds one card, and a module such as
    /// Places of interest can end up with one.
    private var showsPageDots: Bool {
        articleViewModels.count > 1
    }

    private func card(for article: WMFForYouArticleCardViewModel) -> some View {
        // The Random article card is the balanced card with a Shuffle button. Like every other
        // card, it becomes the text-focused card when its article has no image.
        let isRandom = article.module == .random
        return WMFForYouArticleCardView(
            viewModel: article,
            variant: isRandom ? .balanced : WMFForYouCardVariant.variant(for: article.cardIndex),
            variantIndex: article.cardIndex,
            theme: theme,
            onHideModule: { onHideModule(article) },
            onHideCard: { onHideCard(article) },
            onCustomizeInterests: { onCustomizeInterests(article) },
            onTapCard: { onTapCard(article) },
            onSaveCard: { onSaveCard(article) },
            onUnsaveCard: { onUnsaveCard(article) },
            onShareCard: { onShareCard(article) },
            onShuffle: isRandom ? { onShuffle(article) } : nil
        )
    }

    @ViewBuilder
    private var cards: some View {
        ForEach(articleViewModels, id: \.cardUniqueKey) { article in
            card(for: article)
                .containerRelativeFrame(.horizontal)
                .accessibilityFocused($focusedCardKey, equals: article.cardUniqueKey)
                // In a module with one card, "1 of 1" tells the reader nothing.
                .accessibilityValue(Text(showsPageDots ? positionValue(for: article) : ""))
                .accessibilityActions {
                    Button(WMFHomeLocalizedStrings.nextModule) { onGoToNextModule() }
                    if canGoToPreviousModule {
                        Button(WMFHomeLocalizedStrings.previousModule) { onGoToPreviousModule() }
                    }
                }
        }
    }

    var body: some View {
        // Two whole carousels rather than one carousel with a conditional stack inside it:
        // `scrollPosition` reads the layout marked by `scrollTargetLayout`, and it stops reporting
        // when a conditional sits between the scroll view and that layout, which leaves the page
        // dots stuck on the first card.
        if isVoiceOverRunning {
            // A lazy stack keeps only the card on screen and its neighbour, and VoiceOver can only
            // move to a card that exists: from the third card of four the flick finds nothing built
            // and leaves the module. Modules hold a handful of cards, so building them all while
            // VoiceOver runs costs little and makes every card reachable.
            carousel {
                HStack(spacing: 0) {
                    cards
                }
                .scrollTargetLayout()
            }
        } else {
            carousel {
                LazyHStack(spacing: 0) {
                    cards
                }
                .scrollTargetLayout()
            }
        }
    }

    @ViewBuilder
    private func carousel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentPage)
        .onAppear {
            // The card must be one of this carousel's cards. This rejects a card of a different
            // module, and also a card that the user hid while the view was away.
            guard let lastViewedCardKey,
                  articleViewModels.contains(where: { $0.cardUniqueKey == lastViewedCardKey }) else { return }

            currentPage = lastViewedCardKey
        }
        .onChange(of: currentPage) { _, cardKey in
            // A module off screen can change its card too, when its cards reload. That is not
            // the card the reader looks at, so the feed does not remember it.
            if isOnScreen {
                onViewCard(cardKey)
            }
            reportCardOnScreen()
        }
        // A VoiceOver flick moves focus, which is not the same as the carousel settling on a page.
        // Drive the scroll from focus so the dots, the resume-here card, and the impression logging
        // all describe the card actually being read.
        .onChange(of: focusedCardKey) { _, cardKey in
            guard let cardKey,
                  currentPage != cardKey,
                  articleViewModels.contains(where: { $0.cardUniqueKey == cardKey }) else { return }

            withAnimation {
                currentPage = cardKey
            }
        }
        .onChange(of: isOnScreen) { _, _ in
            reportCardOnScreen()
        }
        // The cards of this module changed. When none of the old cards stays (a Places of interest
        // reload), the reader starts again at the first card. Otherwise, such as when a card is
        // hidden, they stay at the same position. The change of `currentPage` reports the new card.
        .onChange(of: articleViewModels.map(\.cardUniqueKey)) { oldKeys, cardKeys in
            guard let currentPage else {
                reportCardOnScreen()
                return
            }
            guard !cardKeys.contains(currentPage), !cardKeys.isEmpty else { return }
            if Set(oldKeys).isDisjoint(with: cardKeys) {
                self.currentPage = cardKeys.first
            } else {
                let oldIndex = oldKeys.firstIndex(of: currentPage) ?? 0
                self.currentPage = cardKeys[min(oldIndex, cardKeys.count - 1)]
            }
        }
        // The horizontal swipe that dismissed the onboarding hint. Only the module on screen may
        // act: a lazy stack also builds the neighbouring modules, and each of them sees the change.
        .onChange(of: swipeOnboardingCardStep) { _, step in
            guard isOnScreen, step != 0 else { return }
            moveCard(by: step)
        }
        .onAppear {
            reportCardOnScreen()
        }
        .overlay {
            if showsPageDots, let currentArticle {
                WMFForYouPageDotsPlacement(article: currentArticle) {
                    pageDots
                }
            }
        }
    }

    private var currentArticle: WMFForYouArticleCardViewModel? {
        articleViewModels.first { $0.cardUniqueKey == currentPageKey }
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(articleViewModels, id: \.cardUniqueKey) { article in
                let isCurrent = article.cardUniqueKey == currentPageKey
                Circle()
                    .fill(isCurrent ? Color(uiColor: WMFColor.white) : Color(uiColor: WMFColor.white).opacity(0.4))
                    .frame(
                        width: isCurrent ? WMFForYouCardMetrics.dotDiameter : WMFForYouCardMetrics.dotDiameter - 1,
                        height: isCurrent ? WMFForYouCardMetrics.dotDiameter : WMFForYouCardMetrics.dotDiameter - 1
                    )
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: currentPageKey)
            }
        }
        .padding(.vertical, WMFForYouCardMetrics.dotsVerticalPadding)
        .padding(.bottom, WMFForYouCardMetrics.dotsBottomInset(safeAreaBottom: WMFForYouCardMetrics.windowSafeAreaBottom))
        .accessibilityHidden(true)
    }
}

// MARK: - Page Dots Placement

/// Puts the page dots at the bottom of the page, and moves them with the content of the card on
/// screen while the page scrolls.
///
/// The content of a text-focused card stays below the header bar while its page scrolls away (see
/// `forYouContentBelowHeader`). The dots sit just under that content, so on such a card they stay
/// with it; otherwise the page would carry them up across the text. On the image-backed cards the
/// content moves with the page, and so do the dots.
///
/// It observes the card, because a card turns text-focused when its image turns out to be missing.
private struct WMFForYouPageDotsPlacement<Dots: View>: View {
    @ObservedObject var article: WMFForYouArticleCardViewModel
    @ViewBuilder let dots: () -> Dots

    @Environment(\.forYouHeaderBottom) private var headerBottom: CGFloat

    private var showsTextFocusedCard: Bool {
        let variant = WMFForYouCardVariant.variant(for: article.cardIndex)
        return WMFForYouCardVariant.effective(variant, imageAvailability: article.imageAvailability) == .textFocused
    }

    var body: some View {
        dots()
            .forYouContentBelowHeader(headerBottom: headerBottom, alignment: .bottom, isActive: showsTextFocusedCard)
            // Moved dots would otherwise draw over the neighbouring page.
            .clipped()
            .allowsHitTesting(false)
    }
}

// MARK: - Mini Card (Variant 3)

private struct WMFForYouMiniCard<Menu: View>: View {
    let title: String
    let description: String?
    let uiImage: UIImage?
    let imageAvailability: WMFForYouArticleCardViewModel.ImageAvailability
    @ViewBuilder let menu: () -> Menu

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font(WMFFont.for(.boldSubheadline)))
                    .foregroundStyle(Color(uiColor: WMFColor.white))
                    .lineLimit(1)
                if let description {
                    Text(description)
                        .font(Font(WMFFont.for(.caption1)))
                        .foregroundStyle(Color(uiColor: WMFColor.white).opacity(0.8))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: WMFForYouCardMetrics.miniCardImageSide, height: WMFForYouCardMetrics.miniCardImageSide)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else if imageAvailability != .unavailable {

                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(uiColor: WMFColor.white).opacity(0.15))
                    .frame(width: WMFForYouCardMetrics.miniCardImageSide, height: WMFForYouCardMetrics.miniCardImageSide)
            }

            menu()
        }
        .frame(minHeight: WMFForYouCardMetrics.miniCardImageSide)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Article Card View

private struct WMFForYouArticleCardView: View {

    @ObservedObject var viewModel: WMFForYouArticleCardViewModel
    @Environment(\.forYouHeaderBottom) private var headerBottom: CGFloat
    let variant: WMFForYouCardVariant
    let variantIndex: Int
    let theme: WMFTheme
    let onHideModule: () -> Void
    let onHideCard: () -> Void
    let onCustomizeInterests: () -> Void
    let onTapCard: () -> Void
    let onSaveCard: () -> Void
    let onUnsaveCard: () -> Void
    let onShareCard: () -> Void
    /// The Shuffle button of the Random article card. Nil for every other card, which shows no
    /// button.
    var onShuffle: (() -> Void)?

    /// A card with a Shuffle button belongs to a module with no page dots, so the button takes
    /// their place above the tab bar. Every other card leaves room for the dots.
    private var contentBottomInset: CGFloat {
        let safeAreaBottom = WMFForYouCardMetrics.windowSafeAreaBottom
        if onShuffle != nil {
            return WMFForYouCardMetrics.dotsBottomInset(safeAreaBottom: safeAreaBottom) + WMFForYouCardMetrics.dotsVerticalPadding
        }
        return WMFForYouCardMetrics.contentBottomInset(safeAreaBottom: safeAreaBottom)
    }

    @ViewBuilder
    private var shuffleButton: some View {
        if let onShuffle {
            Spacer().frame(height: 16)
            Button(action: onShuffle) {
                HStack(spacing: 8) {
                    if let dice = WMFSFSymbolIcon.for(symbol: .diceFill, font: .callout) {
                        Image(uiImage: dice)
                            .renderingMode(.template)
                    }
                    Text(viewModel.shuffleTitle)
                        .font(Font(WMFFont.for(.callout)))
                }
                .foregroundStyle(Color(uiColor: WMFColor.gray800))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(uiColor: WMFColor.blue300), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.cardShuffleButton)
        }
    }

    /// If the assigned variant requires an image but none is available, fall back to textFocused.
    private var effectiveVariant: WMFForYouCardVariant {
        WMFForYouCardVariant.effective(variant, imageAvailability: viewModel.imageAvailability)
    }

    /// The gradient behind the text of an image-backed card.
    ///
    /// The rise from clear to full strength happens above the first line of text, not across it.
    /// Before, the rise took the first eighth of the block, thus the photograph showed through the
    /// title and white text could fall below the AA contrast ratio - the more text, the longer the
    /// rise, and the worse the result.
    private var textGradient: some View {
        GeometryReader { block in
            let fadeHeight = WMFForYouCardMetrics.gradientFadeHeight
            let totalHeight = block.size.height + fadeHeight
            let stop = WMFContrast.stop(for: cardColor)

            LinearGradient(
                stops: [
                    .init(color: stop.color.opacity(0), location: 0),
                    .init(color: stop.color.opacity(stop.opacity), location: fadeHeight / totalHeight),
                    .init(color: Color(uiColor: WMFColor.black), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: block.size.width, height: totalHeight)
            .offset(y: -fadeHeight)
        }
        .allowsHitTesting(false)
    }

    private var cardColor: Color {
        switch effectiveVariant {
        case .textFocused:
            return WMFForYouCardVariant.textFocusedBackgrounds[variantIndex % WMFForYouCardVariant.textFocusedBackgrounds.count]
        default:
            return viewModel.sampledColor ?? Color(uiColor: WMFColor.black)
        }
    }

    @ViewBuilder
    private func overflowMenu<MenuLabel: View>(@ViewBuilder label: @escaping () -> MenuLabel) -> some View {
        Menu {
            Button {
                viewModel.toggleSaved()
                if viewModel.isSaved {
                    onSaveCard()
                } else {
                    onUnsaveCard()
                }
            } label: {
                Label {
                    Text(viewModel.isSaved ? viewModel.unsaveTitle : viewModel.saveTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: viewModel.isSaved ? .bookmarkFill : .bookmark) ?? UIImage())
                }
            }
            .accessibilityIdentifier(viewModel.isSaved ? AccessibilityIdentifiers.ForYou.menuUnsaveItem : AccessibilityIdentifiers.ForYou.menuSaveItem)
            Button { onShareCard() } label: {
                Label {
                    Text(viewModel.shareTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .squareAndArrowUp) ?? UIImage())
                }
            }
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuShareItem)
            Button(role: .destructive, action: onHideCard) {
                Label {
                    Text(viewModel.hideCardTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .eyeSlash) ?? UIImage())
                }
            }
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuHideCardItem)
            Button(role: .destructive, action: onHideModule) {
                Label {
                    Text(viewModel.hideModuleTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .xmarkCircle) ?? UIImage())
                }
            }
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuHideModuleItem)
            Button(action: onCustomizeInterests) {
                Label {
                    Text(viewModel.customizeInterestsTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .sliderHorizontal3) ?? UIImage())
                }
            }
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuCustomizeInterestsItem)
        } label: {
            label()
        }
        .accessibilityLabel(WMFHomeLocalizedStrings.moreOptions)
        .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.cardMenuButton)
    }

    private var floatingMenu: some View {
        overflowMenu {
            Image(uiImage: WMFSFSymbolIcon.for(symbol: .ellipsis) ?? UIImage())
                .foregroundStyle(Color(uiColor: WMFColor.white))
                .shadow(radius: 2)
                .padding(12)
                .background(.ultraThinMaterial, in: Circle())
        }
    }

    private var miniCardMenu: some View {
        overflowMenu {
            Image(uiImage: WMFSFSymbolIcon.for(symbol: .ellipsis) ?? UIImage())
                .foregroundStyle(Color(uiColor: WMFColor.white))
                .padding(8)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {

                // 1. Background
                Group {
                    switch effectiveVariant {
                    case .textFocused:
                        cardColor
                    default:
                        if let uiImage = viewModel.uiImage {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            cardColor
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .ignoresSafeArea()

                // 2. Content
                switch effectiveVariant {

                // MARK: Variant 3: Text-focused (also used as fallback when no image)
                case .textFocused:
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer(minLength: 0)
                        Text(viewModel.extract ?? viewModel.displayTitle)
                            .font(Font(WMFFont.for(.georgiaTitle1)))
                            .foregroundStyle(Color(uiColor: WMFColor.white))
                            .lineLimit(8)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Spacer().frame(height: 16)

                        WMFForYouMiniCard(
                            title: viewModel.displayTitle,
                            description: viewModel.description,
                            uiImage: viewModel.uiImage,
                            imageAvailability: viewModel.imageAvailability,
                            menu: { miniCardMenu }
                        )

                        if !viewModel.headerLabel.format.isEmpty {
                            Spacer().frame(height: 16)
                            WMFForYouHeaderLabelView(headerLabel: viewModel.headerLabel)
                        }

                        shuffleButton
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, contentBottomInset)
                    .forYouContentBelowHeader(headerBottom: headerBottom, alignment: .leading)

                // MARK: Variant 1 & 2: Image-backed
                default:
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 12) {
                            Text(viewModel.displayTitle)
                                .font(Font(WMFFont.for(.georgiaTitle1)))
                                .foregroundStyle(Color(uiColor: WMFColor.white))
                                .shadow(color: cardColor.opacity(0.8), radius: 4)
                                .lineLimit(effectiveVariant == .imageFocused ? 1 : 3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            floatingMenu
                        }

                        let bodyText: String? = {
                            switch effectiveVariant {
                            case .balanced:     return viewModel.extract ?? viewModel.description
                            case .imageFocused: return viewModel.description
                            default:            return nil
                            }
                        }()

                        if let bodyText {
                            Spacer().frame(height: 12)
                            Text(bodyText)
                                .font(Font(WMFFont.for(.body)))
                                .foregroundStyle(Color(uiColor: WMFColor.white).opacity(0.9))
                                .shadow(color: cardColor.opacity(0.8), radius: 4)
                                .lineLimit(effectiveVariant == .imageFocused ? 2 : 5)
                        }

                        if !viewModel.headerLabel.format.isEmpty {
                            Spacer().frame(height: 16)
                            WMFForYouHeaderLabelView(headerLabel: viewModel.headerLabel)
                                .shadow(color: cardColor.opacity(0.8), radius: 4)
                        }

                        shuffleButton
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, contentBottomInset)
                    .frame(width: geometry.size.width, alignment: .leading)
                    .background {
                        textGradient
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .ignoresSafeArea()
            .clipped()
            .environment(\.layoutDirection, viewModel.project.isRTL ? .rightToLeft : .leftToRight)
            .contentShape(Rectangle())
            .onTapGesture { onTapCard() }
            .onAppear { viewModel.load() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(viewModel.accessibilityLabel)
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.card)
            .accessibilityAction { onTapCard() }
            .accessibilityAction(named: Text(viewModel.isSaved ? viewModel.unsaveTitle : viewModel.saveTitle)) {
                viewModel.toggleSaved()
                if viewModel.isSaved {
                    onSaveCard()
                } else {
                    onUnsaveCard()
                }
            }
            .accessibilityAction(named: Text(viewModel.shareTitle)) { onShareCard() }
            .accessibilityAction(named: Text(viewModel.hideCardTitle)) { onHideCard() }
            .accessibilityAction(named: Text(viewModel.hideModuleTitle)) { onHideModule() }
            .accessibilityAction(named: Text(viewModel.customizeInterestsTitle)) { onCustomizeInterests() }
            .accessibilityActions {
                if let onShuffle {
                    Button(viewModel.shuffleTitle) { onShuffle() }
                }
            }
            // Fades the photograph and its sampled colour in when the card finishes loading.
            .animation(.easeOut(duration: 0.2), value: viewModel.loadState == .loading)
        }
    }
}

// MARK: - Where the header bar ends

/// The lowest point of the header bar, in the coordinates of the window.
/// so `WMFHomeView` knows if it needs to limit the text in text-based cards in smaller iPhones
struct WMFForYouHeaderBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct WMFForYouHeaderBottomEnvironmentKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var forYouHeaderBottom: CGFloat {
        get { self[WMFForYouHeaderBottomEnvironmentKey.self] }
        set { self[WMFForYouHeaderBottomEnvironmentKey.self] = newValue }
    }
}
