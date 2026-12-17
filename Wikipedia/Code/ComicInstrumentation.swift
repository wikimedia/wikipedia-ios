import Foundation
import CocoaLumberjackSwift

/// The events of the Revision History Comic (T448984).
///
/// The event spec is not final: the instrument name, the action names and the shared fields
/// (episode, manifest version, acquisition source, first app session) are still open. Until then
/// these methods send nothing and only write to the debug log. The call sites already pass what
/// the entry point events need, so only `record` changes when the spec is ready.
struct ComicInstrumentation: Sendable {

    /// Where the entry point is. The spec also names a For You teaser, which does not exist yet.
    enum EntryPointPlacement: String {
        case profile
    }

    func logEntryPointImpression(placement: EntryPointPlacement, showsIndicator: Bool) {
        record(action: "impression", placement: placement, showsIndicator: showsIndicator)
    }

    func logEntryPointTap(placement: EntryPointPlacement, showsIndicator: Bool) {
        record(action: "click", placement: placement, showsIndicator: showsIndicator)
    }

    private func record(action: String, placement: EntryPointPlacement, showsIndicator: Bool) {
        DDLogDebug("Comic entry point event (not sent): action=\(action) placement=\(placement.rawValue) showsIndicator=\(showsIndicator)")
    }
}
