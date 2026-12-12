import Foundation

/// The tokens one API response used, as its transcript line records them.
struct TranscriptTokenUsage: Equatable {
    var inputTokens = 0
    var cacheWrite5mTokens = 0
    var cacheWrite1hTokens = 0
    var cacheReadTokens = 0
    var outputTokens = 0
    /// Fast mode, which bills every kind of token at a premium.
    var isFast = false

    var totalTokens: Int {
        inputTokens + cacheWrite5mTokens + cacheWrite1hTokens + cacheReadTokens + outputTokens
    }

    /// Everything the request sent the model, cached or not: what Haiku 5.5's
    /// long-prompt tier is measured against.
    var promptTokens: Int {
        inputTokens + cacheWrite5mTokens + cacheWrite1hTokens + cacheReadTokens
    }
}

/// What a model costs per million tokens at Anthropic's API list prices.
///
/// Battery uses these as weights, not as a bill: a plan's limits are drawn down
/// by how much compute a request takes, and the API price is the public measure
/// of that across models and kinds of token. A raw token count is a poor one.
/// Cache reads are most of what an agentic session sends, yet cost 2.5–5% of a
/// fresh input token, and the same work costs twice as much on Fable 5.2 as on
/// Opus 5.5.
///
/// Source: platform.claude.com/docs/en/about-claude/pricing, December 2026.
struct ModelPricing: Equatable {
    let input: Double
    let cacheWrite5m: Double
    let cacheWrite1h: Double
    let cacheRead: Double
    let output: Double
    /// Haiku 5.5 bills every kind of token at a higher rate when a request's
    /// prompt is over a threshold.
    var longPromptThreshold: Int? = nil
    var longPromptMultiplier: Double = 1

    /// Fast mode costs twice the standard rate on every model that offers it,
    /// caching multipliers applied on top.
    static let fastModeMultiplier = 2.0

    /// API-price equivalent of one response, in USD.
    func cost(of usage: TranscriptTokenUsage) -> Double {
        var rate = 1.0
        if let longPromptThreshold, usage.promptTokens > longPromptThreshold {
            rate *= longPromptMultiplier
        }
        if usage.isFast {
            rate *= Self.fastModeMultiplier
        }
        let perMillion = Double(usage.inputTokens) * input
            + Double(usage.cacheWrite5mTokens) * cacheWrite5m
            + Double(usage.cacheWrite1hTokens) * cacheWrite1h
            + Double(usage.cacheReadTokens) * cacheRead
            + Double(usage.outputTokens) * output
        return perMillion * rate / 1_000_000
    }

    // MARK: - Price list

    private static let fable52 = ModelPricing(input: 8, cacheWrite5m: 10, cacheWrite1h: 16, cacheRead: 0.20, output: 40)
    private static let fable51 = ModelPricing(input: 10, cacheWrite5m: 12.50, cacheWrite1h: 20, cacheRead: 0.25, output: 50)
    private static let fable5 = ModelPricing(input: 10, cacheWrite5m: 12.50, cacheWrite1h: 20, cacheRead: 1, output: 50)
    private static let opus55 = ModelPricing(input: 4, cacheWrite5m: 5, cacheWrite1h: 8, cacheRead: 0.20, output: 20)
    private static let opus45 = ModelPricing(input: 5, cacheWrite5m: 6.25, cacheWrite1h: 10, cacheRead: 0.50, output: 25)
    private static let opus4 = ModelPricing(input: 15, cacheWrite5m: 18.75, cacheWrite1h: 30, cacheRead: 1.50, output: 75)
    private static let sonnet55 = ModelPricing(input: 2, cacheWrite5m: 2.50, cacheWrite1h: 4, cacheRead: 0.10, output: 10)
    private static let sonnet5 = ModelPricing(input: 2, cacheWrite5m: 2.50, cacheWrite1h: 4, cacheRead: 0.20, output: 10)
    private static let sonnet4 = ModelPricing(input: 3, cacheWrite5m: 3.75, cacheWrite1h: 6, cacheRead: 0.30, output: 15)
    private static let haiku55 = ModelPricing(
        input: 0.10, cacheWrite5m: 0.125, cacheWrite1h: 0.20, cacheRead: 0.01, output: 0.50,
        longPromptThreshold: 100_000, longPromptMultiplier: 5
    )
    private static let haiku45 = ModelPricing(input: 1, cacheWrite5m: 1.25, cacheWrite1h: 2, cacheRead: 0.10, output: 5)

    /// Keyed by family and version, the way `key(forModel:)` reads an id.
    private static let byModel: [String: ModelPricing] = [
        "fable-5-2": fable52, "mythos-5-2": fable52,
        "fable-5-1": fable51, "mythos-5-1": fable51,
        "fable-5": fable5, "mythos-5": fable5,
        "opus-5-5": opus55,
        "opus-5": opus45, "opus-4-8": opus45, "opus-4-7": opus45, "opus-4-6": opus45, "opus-4-5": opus45,
        "opus-4-1": opus4, "opus-4": opus4,
        "sonnet-5-5": sonnet55,
        "sonnet-5": sonnet5,
        "sonnet-4-6": sonnet4, "sonnet-4-5": sonnet4, "sonnet-4": sonnet4,
        "haiku-5-5": haiku55,
        "haiku-4-5": haiku45,
    ]

    /// A version this list doesn't know is most likely newer than it, so it is
    /// priced as the family's newest.
    private static let newestInFamily: [String: ModelPricing] = [
        "fable": fable52, "mythos": fable52, "opus": opus55, "sonnet": sonnet55, "haiku": haiku55,
    ]

    /// Anything unrecognisable is priced as Claude Code's default model.
    static let fallback = opus55

    /// Pricing for a transcript's `message.model`.
    static func forModel(_ model: String?) -> ModelPricing {
        guard let model, let key = key(forModel: model) else { return fallback }
        if let exact = byModel[key.version.isEmpty ? key.family : "\(key.family)-\(key.version)"] {
            return exact
        }
        return newestInFamily[key.family] ?? fallback
    }

    /// Family and version of a model id, whatever wraps it:
    /// `claude-opus-4-5-20251101`, `claude-sonnet-4-5@20250929`,
    /// `us.anthropic.claude-opus-4-6-v1:0`, `claude-opus-4-6[1m]`, or a bare
    /// alias such as `sonnet`. Legacy ids put the version first
    /// (`claude-3-5-haiku-20241022`).
    static func key(forModel model: String) -> (family: String, version: String)? {
        let lowered = model.lowercased()
        let start = lowered.range(of: "claude-")?.lowerBound ?? lowered.startIndex
        let parts = lowered[start...].split { !$0.isLetter && !$0.isNumber }

        var family: String?
        var version: [Substring] = []
        for part in parts {
            if part.allSatisfy(\.isNumber) {
                // A snapshot date ends the name.
                guard part.count <= 2 else { break }
                version.append(part)
            } else if newestInFamily[String(part)] != nil {
                family = String(part)
            } else if family != nil {
                // A suffix after the name: `v1`, `1m`, `fast`.
                break
            }
        }

        guard let family else { return nil }
        return (family, version.joined(separator: "-"))
    }
}
