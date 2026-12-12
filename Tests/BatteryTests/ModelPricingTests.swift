import XCTest
@testable import Battery

final class ModelPricingTests: XCTestCase {

    private func key(_ model: String) -> String? {
        ModelPricing.key(forModel: model).map { "\($0.family) \($0.version)" }
    }

    func testReadsFamilyAndVersionWhateverWrapsTheID() {
        XCTAssertEqual(key("claude-fable-5-2"), "fable 5-2")
        XCTAssertEqual(key("claude-opus-4-5-20251101"), "opus 4-5")
        XCTAssertEqual(key("claude-sonnet-4-5@20250929"), "sonnet 4-5")
        XCTAssertEqual(key("us.anthropic.claude-opus-4-6-v1:0"), "opus 4-6")
        XCTAssertEqual(key("claude-opus-4-6[1m]"), "opus 4-6")
        XCTAssertEqual(key("claude-3-5-haiku-20241022"), "haiku 3-5")
        XCTAssertEqual(key("sonnet"), "sonnet ")
        XCTAssertNil(key("<synthetic>"))
    }

    func testPricesTheModelsClaudeCodeRuns() {
        XCTAssertEqual(ModelPricing.forModel("claude-fable-5-2").output, 40)
        XCTAssertEqual(ModelPricing.forModel("claude-opus-5-5").input, 4)
        XCTAssertEqual(ModelPricing.forModel("claude-sonnet-5-5").cacheRead, 0.10)
        XCTAssertEqual(ModelPricing.forModel("claude-haiku-5-5").output, 0.50)
        // A bare major version is its own model, not the newest in its line.
        XCTAssertEqual(ModelPricing.forModel("claude-opus-5").input, 5)
        XCTAssertEqual(ModelPricing.forModel("claude-mythos-5-2"), ModelPricing.forModel("claude-fable-5-2"))
    }

    func testUnknownVersionIsPricedAsTheFamilysNewest() {
        XCTAssertEqual(ModelPricing.forModel("claude-opus-6"), ModelPricing.forModel("claude-opus-5-5"))
        XCTAssertEqual(ModelPricing.forModel("claude-fable-6-1"), ModelPricing.forModel("claude-fable-5-2"))
    }

    func testUnrecognisedModelIsPricedAsTheDefault() {
        XCTAssertEqual(ModelPricing.forModel(nil), ModelPricing.fallback)
        XCTAssertEqual(ModelPricing.forModel("<synthetic>"), ModelPricing.fallback)
        XCTAssertEqual(ModelPricing.forModel("gpt-5"), ModelPricing.fallback)
    }

    func testCostWeighsEachKindOfToken() {
        let opus = ModelPricing.forModel("claude-opus-5-5")
        let million = TranscriptTokenUsage(
            inputTokens: 1_000_000,
            cacheWrite5mTokens: 1_000_000,
            cacheWrite1hTokens: 1_000_000,
            cacheReadTokens: 1_000_000,
            outputTokens: 1_000_000
        )
        XCTAssertEqual(opus.cost(of: million), 4 + 5 + 8 + 0.20 + 20, accuracy: 1e-9)
    }

    /// What the per-project share was missing: the same session costs twice as
    /// much on Fable 5.2 as on Opus 5.5.
    func testFableCostsTwiceOpusForTheSameWork() {
        let work = TranscriptTokenUsage(inputTokens: 2_000, cacheWrite1hTokens: 30_000, outputTokens: 1_500)
        let fable = ModelPricing.forModel("claude-fable-5-2").cost(of: work)
        let opus = ModelPricing.forModel("claude-opus-5-5").cost(of: work)
        XCTAssertEqual(fable, 2 * opus, accuracy: 1e-12)
    }

    func testFastModeDoublesEveryKindOfToken() {
        let opus = ModelPricing.forModel("claude-opus-5-5")
        var usage = TranscriptTokenUsage(cacheReadTokens: 50_000, outputTokens: 1_000)
        let standard = opus.cost(of: usage)
        usage.isFast = true
        XCTAssertEqual(opus.cost(of: usage), 2 * standard, accuracy: 1e-12)
    }

    /// Haiku 5.5 prices a request by its whole prompt, cache reads included.
    func testHaikuPromptsOverTheThresholdCostFiveTimesAsMuch() {
        let haiku = ModelPricing.forModel("claude-haiku-5-5")
        let short = TranscriptTokenUsage(inputTokens: 1_000, cacheReadTokens: 99_000, outputTokens: 100)
        var long = short
        long.cacheReadTokens += 1
        XCTAssertEqual(haiku.cost(of: short), (1_000 * 0.10 + 99_000 * 0.01 + 100 * 0.50) / 1_000_000, accuracy: 1e-12)
        XCTAssertEqual(haiku.cost(of: long), (1_000 * 0.50 + 99_001 * 0.05 + 100 * 2.50) / 1_000_000, accuracy: 1e-12)
    }
}
