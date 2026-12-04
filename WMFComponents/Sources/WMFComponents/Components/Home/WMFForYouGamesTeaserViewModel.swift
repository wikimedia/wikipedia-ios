import Foundation
import WMFData
import WMFNativeLocalizations

/// The card of the For You Games module: the first question of today's "Which came first?" game,
/// and a button whose title follows the reader's session.
@MainActor
public final class WMFForYouGamesTeaserViewModel: ObservableObject, Identifiable {

    public typealias GameState = WMFDailyGameContentPreview.GameState

    public let id = UUID()
    public let project: WMFProject

    /// The day of the game, as `yyyy-MM-dd`.
    public let dailyGameDate: String
    public let eventA: WMFWhichCameFirstCardViewModel
    public let eventB: WMFWhichCameFirstCardViewModel

    @Published public private(set) var state: GameState

    /// One key per day and wiki: "Hide this card" hides today's card only, and tomorrow's game
    /// shows again.
    public let cardUniqueKey: String

    /// The button and a tap on an event card. The coordinator opens the splash screen, or the
    /// results screen when the game is complete.
    public var onPlay: ((WMFForYouGamesTeaserViewModel) -> Void)?
    public var onShare: ((WMFForYouGamesTeaserViewModel) -> Void)?
    public var onHideCard: ((WMFForYouGamesTeaserViewModel) -> Void)?
    public var onHideModule: ((WMFForYouGamesTeaserViewModel) -> Void)?

    private let fetchState: @Sendable (WMFProject, String) async -> GameState?
    private var refreshTask: Task<Void, Never>?
    private var sessionObserver: NSObjectProtocol?

    public convenience init(teaser: WMFForYouGamesTeaser, dataController: WMFHomeDataController = .shared) {
        self.init(teaser: teaser, fetchState: { project, date in
            await dataController.fetchForYouGameState(project: project, dailyGameDate: date)
        })
    }

    /// `fetchState` reads the session again when the game posts a change.
    public init(teaser: WMFForYouGamesTeaser, fetchState: @escaping @Sendable (WMFProject, String) async -> GameState?) {
        self.project = teaser.project
        self.dailyGameDate = teaser.dailyGameDate
        self.state = teaser.state
        self.cardUniqueKey = "games_wcf_\(teaser.dailyGameDate)_\(teaser.project.id)"
        self.eventA = WMFWhichCameFirstCardViewModel(event: Self.cardEvent(from: teaser.optionA))
        self.eventB = WMFWhichCameFirstCardViewModel(event: Self.cardEvent(from: teaser.optionB))
        self.fetchState = fetchState

        sessionObserver = NotificationCenter.default.addObserver(
            forName: WMFNSNotification.whichCameFirstSessionDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            // Notification is not Sendable. Read the values before the hop to the main actor.
            let projectID = notification.userInfo?["projectID"] as? String
            let dailyGameDate = notification.userInfo?["dailyGameDate"] as? String
            MainActor.assumeIsolated {
                self?.sessionDidUpdate(projectID: projectID, dailyGameDate: dailyGameDate)
            }
        }
    }

    deinit {
        refreshTask?.cancel()
        if let sessionObserver {
            NotificationCenter.default.removeObserver(sessionObserver)
        }
    }

    private static func cardEvent(from event: WMFWhichCameFirstEvent) -> WMFOnThisDayCardEvent {
        WMFOnThisDayCardEvent(text: event.title, date: event.date, imageURL: event.thumbnailURL)
    }

    func sessionDidUpdate(projectID: String?, dailyGameDate: String?) {
        guard projectID == project.id, dailyGameDate == self.dailyGameDate else { return }
        refreshState()
    }

    /// Reads the session again. The game posts a change after each answer, and the screen calls
    /// this when it comes back, because the game can start a session without an answer.
    public func refreshState() {
        refreshTask?.cancel()
        let fetchState = self.fetchState
        let project = self.project
        let dailyGameDate = self.dailyGameDate
        refreshTask = Task { [weak self] in
            guard let newState = await fetchState(project, dailyGameDate),
                  !Task.isCancelled,
                  let self,
                  newState != self.state else { return }
            self.state = newState
        }
    }

    // MARK: - Presentation

    public var isCompleted: Bool {
        if case .completed = state { return true }
        return false
    }

    /// The reader can share a score only when there is one.
    public var canShare: Bool { isCompleted }

    public var title: String {
        WMFLocalizedString("which-came-first-title", value: "Which came first?", comment: "Title prompt shown to the user during the Which Came First game")
    }

    public var buttonTitle: String {
        switch state {
        case .notStarted:
            return CommonStrings.playTodaysGameTitle
        case .inProgress:
            return CommonStrings.continueGameTitle
        case .completed:
            return WMFLocalizedString("which-came-first-splash-review-button", value: "Review results", comment: "Button title to review results of a completed Which Came First game.")
        }
    }

    public var shareTitle: String { CommonStrings.shortShareTitle }
    public var hideCardTitle: String { WMFHomeLocalizedStrings.hideCard }
    public var hideModuleTitle: String { WMFHomeLocalizedStrings.hideModule }

    public var accessibilityLabel: String {
        [title, eventA.event.text, eventB.event.text].joined(separator: ", ")
    }

    /// The element ID that the feed logs for a tap on the button or on an event card.
    public var playLoggingElementID: String {
        switch state {
        case .notStarted: return "game_enter"
        case .inProgress: return "game_continue"
        case .completed: return "review_results"
        }
    }
}
