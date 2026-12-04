import Foundation

/// The arm of the native web games experiment a reader can be assigned to.
///
/// The assignment itself is not implemented yet: developer settings force a group, and an
/// unforced build shows the control arm until the experiment assigns for real.
public enum WMFWebGamesExperimentGroup: Int, CaseIterable, Sendable {
    case control = 0
    case groupA = 1
    case groupB = 2

    /// The web game this arm offers. The control arm offers none.
    public var webGame: WMFWebGame? {
        switch self {
        case .control:
            return nil
        case .groupA:
            return .wikiRun
        case .groupB:
            return .worldOfWikipedia
        }
    }
}
