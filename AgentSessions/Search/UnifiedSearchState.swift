import Foundation
import Combine

final class UnifiedSearchState: ObservableObject {
    @Published var query: String = ""
    @Published var autoJumpSessionID: String? = nil
    @Published var autoJumpToken: Int = 0
    /// The Search options form under the search field is open. The filter chips and the
    /// Search menu open it too.
    @Published var showOptions = false
    /// Text that replaces what the search field shows, even mid-edit, set by the filter chips.
    private(set) var fieldReplacement = ""
    @Published private(set) var fieldReplacementToken = 0

    func replaceFieldText(_ text: String) {
        fieldReplacement = text
        fieldReplacementToken &+= 1
    }
    /// Text the jump should land on (the start of the result's excerpt), when known.
    var autoJumpAnchor: String? = nil

    func requestAutoJump(sessionID: String?, anchor: String? = nil) {
        autoJumpAnchor = anchor
        autoJumpSessionID = sessionID
        autoJumpToken &+= 1
    }
}
