import Foundation

public enum OutputFormat: String {
    case text
    case json
}

public enum HitchReporter {
    public static func render(_ analysis: HitchAnalysis, format: OutputFormat) throws -> String {
        switch format {
        case .text:
            return renderText(analysis)
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(analysis)
            return String(decoding: data, as: UTF8.self)
        }
    }

    private static func renderText(_ analysis: HitchAnalysis) -> String {
        var lines: [String] = []
        lines.append("InstrumentKit Hitch Report")
        lines.append("source: \(analysis.source)")
        lines.append(String(format: "deadline: %.2f ms", analysis.deadlineMS))
        lines.append("global hitch rate: \(percent(analysis.globalHitchRate)) (\(analysis.totalHitches)/\(analysis.totalFrames) frames)")

        if !analysis.screens.isEmpty {
            lines.append("")
            lines.append("Per screen")
            for screen in analysis.screens {
                lines.append("  \(screen.screen): \(percent(screen.hitchRate)) (\(screen.hitchCount)/\(screen.frameCount))")
            }
        }

        if !analysis.topSlowViewBodies.isEmpty {
            lines.append("")
            lines.append("Top slow view bodies")
            for (index, stat) in analysis.topSlowViewBodies.enumerated() {
                lines.append(
                    String(
                        format: "  %d. %@ [%@] max %.2f ms avg %.2f ms samples %d",
                        index + 1,
                        stat.viewName,
                        stat.screen,
                        stat.maxDurationMS,
                        stat.averageDurationMS,
                        stat.sampleCount
                    )
                )
            }
        }

        if !analysis.updateAlerts.isEmpty {
            lines.append("")
            lines.append("Update alerts")
            for alert in analysis.updateAlerts {
                lines.append("  \(alert.viewName) updated \(alert.occurrences)x during \(alert.action) (threshold \(alert.threshold))")
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func percent(_ value: Double) -> String {
        String(format: "%.2f%%", value * 100)
    }
}
