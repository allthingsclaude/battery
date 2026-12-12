import Foundation

/// Token usage attributed to a local Claude Code project for a time window.
struct ProjectTokenUsage: Identifiable, Equatable {
    let id: String
    let name: String
    let path: String
    /// Every token the project's responses used, each response counted once.
    let tokens: Int
    /// Share of the window's usage, weighted by model and kind of token at API
    /// prices (see `ModelPricing`), so it can differ from the share of `tokens`.
    let percentage: Double

    /// Id of the row that rolls up everything past the named projects.
    static let otherProjectsID = "__other_projects__"

    var isOtherProjects: Bool { id == Self.otherProjectsID }
}
