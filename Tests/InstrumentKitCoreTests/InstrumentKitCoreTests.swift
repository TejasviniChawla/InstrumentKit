import Foundation
import Testing
@testable import InstrumentKitCore

struct InstrumentKitCoreTests {
    @Test
    func analyzesFixtureAndFindsHitches() throws {
        let fixture = try #require(Bundle.module.url(forResource: "sample-export", withExtension: "xml"))

        let analysis = try XCTraceAnalyzer.analyze(
            options: AnalyzeOptions(
                inputPath: fixture.path,
                deadlineMS: 16.0,
                topCount: 3,
                updateAlertThreshold: 20
            )
        )

        #expect(analysis.totalFrames == 8)
        #expect(analysis.totalHitches == 3)
        #expect(abs(analysis.globalHitchRate - 0.375) < 0.0001)
        #expect(analysis.screens.count == 2)
        #expect(analysis.topSlowViewBodies.first?.viewName == "DetailHeroView.body")
        #expect(analysis.updateAlerts.first?.occurrences == 47)
    }

    @Test
    func rendersStableJSONOutput() throws {
        let analysis = HitchAnalysis(
            source: "fixture.xml",
            deadlineMS: 16.67,
            totalFrames: 10,
            totalHitches: 1,
            globalHitchRate: 0.1,
            screens: [
                ScreenReport(screen: "HomeScreen", hitchCount: 1, frameCount: 10, hitchRate: 0.1),
            ],
            topSlowViewBodies: [
                ViewBodyStat(
                    viewName: "FeedRowView.body",
                    screen: "HomeScreen",
                    sampleCount: 4,
                    hitchCount: 1,
                    averageDurationMS: 10,
                    maxDurationMS: 18,
                    totalDurationMS: 40
                ),
            ],
            updateAlerts: [
                UpdateAlert(viewName: "FeedRowView.body", action: "tap", occurrences: 47, threshold: 20),
            ]
        )

        let json = try HitchReporter.render(analysis, format: .json)
        #expect(json.contains("\"globalHitchRate\" : 0.1"))
        #expect(json.contains("\"viewName\" : \"FeedRowView.body\""))
    }
}
