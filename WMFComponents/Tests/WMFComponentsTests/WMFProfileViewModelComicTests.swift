import XCTest
@testable import WMFComponents
@testable import WMFData

@MainActor
final class WMFProfileViewModelComicTests: XCTestCase {

    private final class DelegateSpy: ProfileCoordinatorDelegate {
        var actions: [ProfileAction] = []

        func handleProfileAction(_ action: ProfileAction) {
            actions.append(action)
        }
    }

    private let localizedStrings = WMFProfileViewModel.LocalizedStrings(
        pageTitle: "Account",
        notificationsTitle: "Notifications",
        userPageTitle: "User page",
        talkPageTitle: "Talk page",
        watchlistTitle: "Watchlist",
        logOutTitle: "Log out",
        donateTitle: "Donate",
        settingsTitle: "Settings",
        joinWikipediaTitle: "Join Wikipedia",
        joinWikipediaSubtext: "Join subtext",
        donateSubtext: "Donate subtext",
        yearInReviewTitle: "Year in Review",
        yearInReviewLoggedOutSubtext: "Year in Review subtext",
        comicTitle: "Comic"
    )

    /// Logged in, temporary account and logged out.
    private let accountStates: [(isLoggedIn: Bool, isTemporaryAccount: Bool)] = [(true, false), (false, true), (false, false)]

    private func makeViewModel(isLoggedIn: Bool = false, isTemporaryAccount: Bool = false, comicEntryPoint: WMFComicEntryPoint?, delegate: DelegateSpy? = nil) -> WMFProfileViewModel {
        WMFProfileViewModel(isLoggedIn: isLoggedIn, isTemporaryAccount: isTemporaryAccount, localizedStrings: localizedStrings, inboxCount: 0, comicEntryPoint: comicEntryPoint, coordinatorDelegate: delegate)
    }

    private func comicItem(in viewModel: WMFProfileViewModel) -> ProfileListItem? {
        viewModel.profileSections.flatMap(\.listItems).first { $0.accessibilityIdentifier == AccessibilityIdentifiers.Profile.comicRow }
    }

    func testComicRowIsHiddenWithoutEntryPoint() {
        for state in accountStates {
            let viewModel = makeViewModel(isLoggedIn: state.isLoggedIn, isTemporaryAccount: state.isTemporaryAccount, comicEntryPoint: nil)

            XCTAssertNil(comicItem(in: viewModel))
        }
    }

    func testComicRowHasItsOwnSectionBetweenDonateAndSettings() throws {
        for state in accountStates {
            let viewModel = makeViewModel(isLoggedIn: state.isLoggedIn, isTemporaryAccount: state.isTemporaryAccount, comicEntryPoint: WMFComicEntryPoint(showsIndicator: false))
            let sections = viewModel.profileSections
            let comicIndex = try XCTUnwrap(sections.firstIndex { $0.listItems.contains { $0.accessibilityIdentifier == AccessibilityIdentifiers.Profile.comicRow } })

            XCTAssertEqual(sections[comicIndex].listItems.count, 1)
            XCTAssertEqual(sections[comicIndex].listItems.first?.text, "Comic")
            XCTAssertEqual(sections[comicIndex - 1].listItems.first?.isDonate, true)
            XCTAssertEqual(sections[comicIndex + 1].listItems.first?.accessibilityIdentifier, AccessibilityIdentifiers.Profile.settingsRow)
            XCTAssertEqual(comicIndex + 1, sections.count - 1)
        }
    }

    func testComicRowShowsIndicatorOnlyWhenEntryPointDoes() throws {
        let withIndicator = try XCTUnwrap(comicItem(in: makeViewModel(comicEntryPoint: WMFComicEntryPoint(showsIndicator: true))))
        let withoutIndicator = try XCTUnwrap(comicItem(in: makeViewModel(comicEntryPoint: WMFComicEntryPoint(showsIndicator: false))))

        XCTAssertEqual(withIndicator.hasNotifications, true)
        XCTAssertFalse(withIndicator.needsNotificationCount)
        XCTAssertTrue(withIndicator.showsIndicatorNextToTitle)
        XCTAssertEqual(withoutIndicator.hasNotifications, false)
    }

    func testTapLogsThenShowsComic() throws {
        let delegate = DelegateSpy()
        let item = try XCTUnwrap(comicItem(in: makeViewModel(comicEntryPoint: WMFComicEntryPoint(showsIndicator: true), delegate: delegate)))

        item.action()

        XCTAssertEqual(delegate.actions, [.logComicEntryPointTap(showsIndicator: true), .showComic])
    }

    func testImpressionIsLoggedOnceEvenWhenSectionsAreBuiltAgain() throws {
        let delegate = DelegateSpy()
        let viewModel = makeViewModel(comicEntryPoint: WMFComicEntryPoint(showsIndicator: false), delegate: delegate)

        try XCTUnwrap(comicItem(in: viewModel)).onAppear?()
        // Builds the sections again, so the new row appears again.
        viewModel.isLoadingDonateConfigs = true
        try XCTUnwrap(comicItem(in: viewModel)).onAppear?()

        XCTAssertEqual(delegate.actions, [.logComicEntryPointImpression(showsIndicator: false)])
    }
}
