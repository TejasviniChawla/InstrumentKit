import Foundation

public enum XCTraceRunner {
    @discardableResult
    public static func runRecord(options: RecordOptions) throws -> HitchAnalysis {
        let fileManager = FileManager.default
        let temporaryDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("instrumentkit-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)

        let traceOutputPath = options.traceOutputPath ?? temporaryDirectory.appendingPathComponent("capture.trace").path
        let exportOutputPath = options.exportOutputPath ?? temporaryDirectory.appendingPathComponent("capture.xml").path

        var arguments = [
            "xctrace",
            "record",
            "--template", options.template,
            "--output", traceOutputPath,
            "--time-limit", options.timeLimit,
        ]

        if let device = options.device {
            arguments.append(contentsOf: ["--device", device])
        }

        arguments.append("--launch")
        arguments.append("--")
        arguments.append(options.appPath)
        arguments.append(contentsOf: options.launchArguments)

        do {
            try runProcess(arguments: ["xcrun"] + arguments)
        } catch {
            throw ExitCodeError(
                """
                Unable to run xctrace record. Make sure Xcode command line tools are installed and `xcrun xctrace` is available.
                Original error: \(error.localizedDescription)
                """
            )
        }

        _ = try exportTraceBundle(at: traceOutputPath, outputPath: exportOutputPath)

        return try XCTraceAnalyzer.analyze(
            options: AnalyzeOptions(
                inputPath: exportOutputPath,
                deadlineMS: options.deadlineMS,
                topCount: options.topCount,
                updateAlertThreshold: options.updateAlertThreshold,
                failAboveRate: options.failAboveRate
            )
        )
    }

    public static func exportTraceBundle(at path: String) throws -> String {
        let outputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("instrumentkit-export-\(UUID().uuidString).xml").path
        return try exportTraceBundle(at: path, outputPath: outputPath)
    }

    @discardableResult
    public static func exportTraceBundle(at path: String, outputPath: String) throws -> String {
        let attempts: [[String]] = [
            ["xcrun", "xctrace", "export", "--input", path, "--output", outputPath],
            ["xcrun", "xctrace", "export", "--input", path, "--output", outputPath, "--toc"],
        ]

        var lastError: Error?

        for arguments in attempts {
            do {
                try runProcess(arguments: arguments)
                return outputPath
            } catch {
                lastError = error
            }
        }

        throw ExitCodeError(
            """
            Unable to export \(path) to XML with xctrace. You can still export XML manually and run `instrumentkit analyze --input exported.xml`.
            Original error: \(lastError?.localizedDescription ?? "unknown error")
            """
        )
    }
}

private extension XCTraceRunner {
    static func runProcess(arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ExitCodeError(message?.isEmpty == false ? message! : "Command failed: \(arguments.joined(separator: " "))")
        }
    }
}
