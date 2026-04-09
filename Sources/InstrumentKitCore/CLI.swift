import Foundation

public enum InstrumentKitCLI {
    public static func main(arguments: [String]) throws {
        guard let command = arguments.first else {
            print(usage)
            return
        }

        switch command {
        case "analyze":
            try runAnalyze(arguments: Array(arguments.dropFirst()))
        case "record":
            try runRecord(arguments: Array(arguments.dropFirst()))
        case "help", "--help", "-h":
            print(usage)
        default:
            throw ExitCodeError("Unknown command `\(command)`.\n\n\(usage)", code: 2)
        }
    }

    private static func runAnalyze(arguments: [String]) throws {
        let parser = ArgumentCursor(arguments)
        let inputPath = try parser.requiredValue(for: "--input")
        let deadlineMS = parser.doubleValue(for: "--deadline-ms") ?? 16.67
        let topCount = parser.intValue(for: "--top") ?? 3
        let threshold = parser.intValue(for: "--update-threshold") ?? 20
        let failAboveRate = parser.doubleValue(for: "--fail-above-rate")
        let outputPath = parser.value(for: "--output")
        let format = OutputFormat(rawValue: parser.value(for: "--format") ?? "text") ?? .text

        try parser.throwIfUnusedFlagsRemain()

        let analysis = try XCTraceAnalyzer.analyze(
            options: AnalyzeOptions(
                inputPath: inputPath,
                deadlineMS: deadlineMS,
                topCount: topCount,
                updateAlertThreshold: threshold,
                failAboveRate: failAboveRate
            )
        )

        try emit(analysis: analysis, format: format, outputPath: outputPath)
        try enforceThreshold(rate: analysis.globalHitchRate, threshold: failAboveRate)
    }

    private static func runRecord(arguments: [String]) throws {
        let parser = ArgumentCursor(arguments)
        let appPath = try parser.requiredValue(for: "--app")
        let template = parser.value(for: "--template") ?? "Animation Hitches"
        let timeLimit = parser.value(for: "--time-limit") ?? "10s"
        let traceOutput = parser.value(for: "--trace-output")
        let exportOutput = parser.value(for: "--export-output")
        let device = parser.value(for: "--device")
        let deadlineMS = parser.doubleValue(for: "--deadline-ms") ?? 16.67
        let topCount = parser.intValue(for: "--top") ?? 3
        let threshold = parser.intValue(for: "--update-threshold") ?? 20
        let failAboveRate = parser.doubleValue(for: "--fail-above-rate")
        let outputPath = parser.value(for: "--output")
        let format = OutputFormat(rawValue: parser.value(for: "--format") ?? "text") ?? .text
        let launchArguments = parser.values(for: "--launch-arg")

        try parser.throwIfUnusedFlagsRemain()

        let analysis = try XCTraceRunner.runRecord(
            options: RecordOptions(
                appPath: appPath,
                template: template,
                timeLimit: timeLimit,
                traceOutputPath: traceOutput,
                exportOutputPath: exportOutput,
                device: device,
                launchArguments: launchArguments,
                deadlineMS: deadlineMS,
                topCount: topCount,
                updateAlertThreshold: threshold,
                failAboveRate: failAboveRate
            )
        )

        try emit(analysis: analysis, format: format, outputPath: outputPath)
        try enforceThreshold(rate: analysis.globalHitchRate, threshold: failAboveRate)
    }

    private static func emit(analysis: HitchAnalysis, format: OutputFormat, outputPath: String?) throws {
        let rendered = try HitchReporter.render(analysis, format: format)

        if let outputPath {
            try rendered.write(to: URL(fileURLWithPath: outputPath), atomically: true, encoding: .utf8)
        } else {
            print(rendered)
        }
    }

    private static func enforceThreshold(rate: Double, threshold: Double?) throws {
        guard let threshold, rate > threshold else { return }
        throw ExitCodeError(
            String(format: "Hitch rate %.4f exceeded threshold %.4f", rate, threshold),
            code: 3
        )
    }

    private static let usage = """
    instrumentkit

    Usage:
      instrumentkit analyze --input exported.xml [--format text|json] [--deadline-ms 16.67] [--top 3] [--fail-above-rate 0.05]
      instrumentkit record --app /path/My.app [--template "Animation Hitches"] [--time-limit 10s] [--launch-arg value] [--format json]

    Notes:
      - `.trace` bundles are supported by first attempting `xcrun xctrace export`.
      - The parser uses heuristic attribution so it can work across different exported xctrace XML layouts.
      - JSON output is intended for CI checks and artifact upload.
    """
}

private final class ArgumentCursor {
    private var arguments: [String]

    init(_ arguments: [String]) {
        self.arguments = arguments
    }

    func value(for flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else {
            return nil
        }
        let value = arguments[index + 1]
        arguments.removeSubrange(index...(index + 1))
        return value
    }

    func values(for flag: String) -> [String] {
        var collected: [String] = []

        while let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) {
            collected.append(arguments[index + 1])
            arguments.removeSubrange(index...(index + 1))
        }

        return collected
    }

    func requiredValue(for flag: String) throws -> String {
        guard let value = value(for: flag) else {
            throw ExitCodeError("Missing required flag \(flag).", code: 2)
        }

        return value
    }

    func intValue(for flag: String) -> Int? {
        value(for: flag).flatMap(Int.init)
    }

    func doubleValue(for flag: String) -> Double? {
        value(for: flag).flatMap(Double.init)
    }

    func throwIfUnusedFlagsRemain() throws {
        guard arguments.isEmpty else {
            throw ExitCodeError("Unexpected arguments: \(arguments.joined(separator: " "))", code: 2)
        }
    }
}
