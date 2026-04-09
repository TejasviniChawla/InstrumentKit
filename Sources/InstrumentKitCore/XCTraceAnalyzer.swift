import Foundation

public enum XCTraceAnalyzer {
    public static func analyze(options: AnalyzeOptions) throws -> HitchAnalysis {
        let inputURL = URL(fileURLWithPath: options.inputPath)
        let xmlPath: String

        if inputURL.pathExtension == "trace" {
            xmlPath = try XCTraceRunner.exportTraceBundle(at: options.inputPath)
        } else {
            xmlPath = options.inputPath
        }

        let root = try XMLDocumentLoader.load(from: xmlPath)
        let samples = extractSamples(from: root)
        return buildAnalysis(
            samples: samples,
            source: options.inputPath,
            deadlineMS: options.deadlineMS,
            topCount: options.topCount,
            updateAlertThreshold: options.updateAlertThreshold
        )
    }

    static func buildAnalysis(
        samples: [TimingSample],
        source: String,
        deadlineMS: Double,
        topCount: Int,
        updateAlertThreshold: Int
    ) -> HitchAnalysis {
        let frameSamples = samples.filter { classify($0) == .frame }
        let viewBodySamples = samples.filter {
            let kind = classify($0)
            return kind == .viewBody || (kind == .update && $0.label.localizedCaseInsensitiveContains("body"))
        }

        let totalFrames: Int
        let totalHitches: Int
        let screenReports: [ScreenReport]

        if frameSamples.isEmpty {
            let estimated = estimateFrames(from: samples, deadlineMS: deadlineMS)
            totalFrames = max(estimated, 1)
            totalHitches = samples.filter { candidateForHitch($0) && ($0.durationMS ?? 0) > deadlineMS }.count

            let grouped = Dictionary(grouping: samples.filter { candidateForHitch($0) }) { normalizedScreenName(for: $0) }
            screenReports = grouped.keys.sorted().map { screen in
                let items = grouped[screen] ?? []
                let screenHitches = items.filter { ($0.durationMS ?? 0) > deadlineMS }.count
                let frameCount = max(estimateFrames(from: items, deadlineMS: deadlineMS), screenHitches)
                return ScreenReport(
                    screen: screen,
                    hitchCount: screenHitches,
                    frameCount: max(frameCount, 1),
                    hitchRate: frameCount > 0 ? Double(screenHitches) / Double(frameCount) : 0
                )
            }
        } else {
            totalFrames = frameSamples.count
            totalHitches = frameSamples.filter { ($0.durationMS ?? 0) > deadlineMS }.count

            let grouped = Dictionary(grouping: frameSamples) { normalizedScreenName(for: $0) }
            screenReports = grouped.keys.sorted().map { screen in
                let items = grouped[screen] ?? []
                let screenHitches = items.filter { ($0.durationMS ?? 0) > deadlineMS }.count
                return ScreenReport(
                    screen: screen,
                    hitchCount: screenHitches,
                    frameCount: items.count,
                    hitchRate: items.isEmpty ? 0 : Double(screenHitches) / Double(items.count)
                )
            }
        }

        let topSlowViewBodies = buildViewBodyStats(from: viewBodySamples, deadlineMS: deadlineMS, topCount: topCount)
        let updateAlerts = buildUpdateAlerts(from: samples, threshold: updateAlertThreshold)

        return HitchAnalysis(
            source: source,
            deadlineMS: deadlineMS,
            totalFrames: totalFrames,
            totalHitches: totalHitches,
            globalHitchRate: totalFrames > 0 ? Double(totalHitches) / Double(totalFrames) : 0,
            screens: screenReports,
            topSlowViewBodies: topSlowViewBodies,
            updateAlerts: updateAlerts
        )
    }
}

private enum SampleKind {
    case frame
    case viewBody
    case update
    case hitchMarker
    case other
}

private extension XCTraceAnalyzer {
    static func extractSamples(from root: XMLNode) -> [TimingSample] {
        var samples: [TimingSample] = []
        traverse(node: root, ancestry: [], inheritedScreen: nil, inheritedAction: nil, into: &samples)
        return samples
    }

    static func traverse(
        node: XMLNode,
        ancestry: [String],
        inheritedScreen: String?,
        inheritedAction: String?,
        into samples: inout [TimingSample]
    ) {
        let path = (ancestry + [node.name]).joined(separator: "/")
        let screen = extractValue(from: node, keys: ["screen", "scene", "window", "host", "view-controller"]) ?? inheritedScreen
        let action = extractValue(from: node, keys: ["action", "gesture", "interaction", "trigger"]) ?? inheritedAction
        let durationMS = extractDurationMS(from: node)
        let startMS = extractStartMS(from: node)
        let updateCount = extractCount(from: node, keys: ["count", "update-count", "updates"])
        let label = extractLabel(from: node, fallbackPath: path)

        if durationMS != nil || updateCount != nil || label != path {
            samples.append(
                TimingSample(
                    elementName: node.name,
                    path: path,
                    label: label,
                    durationMS: durationMS,
                    startMS: startMS,
                    screen: screen,
                    action: action,
                    updateCount: updateCount,
                    attributes: node.attributes
                )
            )
        }

        for child in node.children {
            traverse(
                node: child,
                ancestry: ancestry + [node.name],
                inheritedScreen: screen,
                inheritedAction: action,
                into: &samples
            )
        }
    }

    static func classify(_ sample: TimingSample) -> SampleKind {
        let haystack = ([sample.elementName, sample.path, sample.label] + sample.attributes.keys + sample.attributes.values)
            .joined(separator: " ")
            .lowercased()
        let hasTiming = sample.durationMS != nil

        if haystack.contains("view.body") || haystack.contains(".body") || haystack.contains("view body") || haystack.contains("swiftui body") {
            return .viewBody
        }

        if hasTiming && (haystack.contains("hitch") || haystack.contains("hang")) {
            return .hitchMarker
        }

        if hasTiming && (haystack.contains("frame") || haystack.contains("display") || haystack.contains("vsync") || haystack.contains("render")) {
            return .frame
        }

        if sample.updateCount != nil || (hasTiming && (haystack.contains("update") || haystack.contains("diff") || haystack.contains("recompute") || haystack.contains("invalidate"))) {
            return .update
        }

        return .other
    }

    static func candidateForHitch(_ sample: TimingSample) -> Bool {
        switch classify(sample) {
        case .frame, .viewBody, .update, .hitchMarker:
            return true
        case .other:
            return false
        }
    }

    static func buildViewBodyStats(from samples: [TimingSample], deadlineMS: Double, topCount: Int) -> [ViewBodyStat] {
        let grouped = Dictionary(grouping: samples) { sample in
            "\(normalizedScreenName(for: sample))::\(normalizedViewName(for: sample.label))"
        }

        return grouped.values.compactMap { items in
            guard let first = items.first else { return nil }
            let durations = items.compactMap(\.durationMS)
            guard !durations.isEmpty else { return nil }
            let screen = normalizedScreenName(for: first)
            return ViewBodyStat(
                viewName: normalizedViewName(for: first.label),
                screen: screen,
                sampleCount: items.count,
                hitchCount: items.filter { ($0.durationMS ?? 0) > deadlineMS }.count,
                averageDurationMS: durations.reduce(0, +) / Double(durations.count),
                maxDurationMS: durations.max() ?? 0,
                totalDurationMS: durations.reduce(0, +)
            )
        }
        .sorted {
            if $0.maxDurationMS == $1.maxDurationMS {
                return $0.totalDurationMS > $1.totalDurationMS
            }
            return $0.maxDurationMS > $1.maxDurationMS
        }
        .prefix(topCount)
        .map { $0 }
    }

    static func buildUpdateAlerts(from samples: [TimingSample], threshold: Int) -> [UpdateAlert] {
        let explicitAlerts = samples.compactMap { sample -> UpdateAlert? in
            guard let updateCount = sample.updateCount, updateCount > threshold else { return nil }
            return UpdateAlert(
                viewName: normalizedViewName(for: sample.label),
                action: sample.action ?? "unknown-action",
                occurrences: updateCount,
                threshold: threshold
            )
        }

        if !explicitAlerts.isEmpty {
            return explicitAlerts.sorted { $0.occurrences > $1.occurrences }
        }

        let actionSamples = samples.filter { classify($0) == .viewBody || classify($0) == .update }
        let grouped = Dictionary(grouping: actionSamples) { sample in
            "\(sample.action ?? "trace")::\(normalizedViewName(for: sample.label))"
        }

        return grouped.compactMap { key, items in
            guard items.count > threshold else { return nil }
            let parts = key.split(separator: "::", maxSplits: 1).map(String.init)
            return UpdateAlert(
                viewName: parts.count > 1 ? parts[1] : normalizedViewName(for: items[0].label),
                action: parts.first ?? "trace",
                occurrences: items.count,
                threshold: threshold
            )
        }
        .sorted { $0.occurrences > $1.occurrences }
    }

    static func normalizedScreenName(for sample: TimingSample) -> String {
        if let screen = sample.screen, !screen.isEmpty {
            return screen
        }

        let segments = sample.label.split(separator: "/").map(String.init)
        if let candidate = segments.first(where: { $0.localizedCaseInsensitiveContains("screen") }) {
            return candidate
        }

        return "Global"
    }

    static func normalizedViewName(for label: String) -> String {
        let separators = CharacterSet(charactersIn: "/>")
        let components = label.components(separatedBy: separators).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let picked = components.last { $0.contains("View") || $0.contains(".body") || $0.contains("body") } ?? label
        return picked
            .replacingOccurrences(of: "SwiftUI ", with: "")
            .replacingOccurrences(of: " view body", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func estimateFrames(from samples: [TimingSample], deadlineMS: Double) -> Int {
        let timestamps = samples.compactMap { sample -> Double? in
            guard let start = sample.startMS, let duration = sample.durationMS else { return nil }
            return start + duration
        }
        let startTimes = samples.compactMap(\.startMS)

        if let minimum = startTimes.min(), let maximum = timestamps.max(), maximum > minimum {
            return max(Int(((maximum - minimum) / deadlineMS).rounded(.up)), samples.filter { classify($0) == .frame }.count)
        }

        let durations = samples.compactMap(\.durationMS)
        if !durations.isEmpty {
            return max(Int((durations.reduce(0, +) / deadlineMS).rounded(.up)), durations.count)
        }

        return 0
    }

    static func extractDurationMS(from node: XMLNode) -> Double? {
        let durationKeys = ["duration", "duration-ms", "duration_ms", "elapsed", "elapsed-time", "latency", "frame-time", "time"]

        for key in durationKeys {
            if let value = node.attributes.first(where: { normalizedKey($0.key) == normalizedKey(key) })?.value,
               let parsed = parseDurationMS(value, hint: key) {
                return parsed
            }
        }

        for child in node.children {
            if durationKeys.contains(where: { normalizedKey(child.name) == normalizedKey($0) }),
               let parsed = parseDurationMS(child.text, hint: child.name) {
                return parsed
            }
        }

        return nil
    }

    static func extractStartMS(from node: XMLNode) -> Double? {
        let startKeys = ["start", "start-ms", "start_ms", "timestamp", "begin", "time-start"]

        for key in startKeys {
            if let value = node.attributes.first(where: { normalizedKey($0.key) == normalizedKey(key) })?.value,
               let parsed = parseDurationMS(value, hint: key) {
                return parsed
            }
        }

        return nil
    }

    static func extractCount(from node: XMLNode, keys: [String]) -> Int? {
        for key in keys {
            if let value = node.attributes.first(where: { normalizedKey($0.key) == normalizedKey(key) })?.value,
               let count = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return count
            }
        }

        return nil
    }

    static func extractValue(from node: XMLNode, keys: [String]) -> String? {
        for key in keys {
            if let match = node.attributes.first(where: { normalizedKey($0.key) == normalizedKey(key) })?.value,
               !match.isEmpty {
                return match
            }
        }

        for child in node.children {
            if keys.contains(where: { normalizedKey(child.name) == normalizedKey($0) }) && !child.text.isEmpty {
                return child.text
            }
        }

        return nil
    }

    static func extractLabel(from node: XMLNode, fallbackPath: String) -> String {
        let labelKeys = ["name", "label", "title", "identifier", "symbol", "view", "body", "screen", "event"]

        if let label = extractValue(from: node, keys: labelKeys), !label.isEmpty {
            return label
        }

        if !node.text.isEmpty && node.text.count < 120 {
            return node.text
        }

        return fallbackPath
    }

    static func normalizedKey(_ key: String) -> String {
        key.lowercased().replacingOccurrences(of: "_", with: "-")
    }

    static func parseDurationMS(_ raw: String, hint: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasSuffix("ms"), let value = Double(trimmed.replacingOccurrences(of: "ms", with: "").trimmingCharacters(in: .whitespaces)) {
            return value
        }

        if trimmed.hasSuffix("us"), let value = Double(trimmed.replacingOccurrences(of: "us", with: "").trimmingCharacters(in: .whitespaces)) {
            return value / 1_000
        }

        if trimmed.hasSuffix("ns"), let value = Double(trimmed.replacingOccurrences(of: "ns", with: "").trimmingCharacters(in: .whitespaces)) {
            return value / 1_000_000
        }

        if trimmed.hasSuffix("s"), let value = Double(trimmed.replacingOccurrences(of: "s", with: "").trimmingCharacters(in: .whitespaces)) {
            return value * 1_000
        }

        guard let value = Double(trimmed) else { return nil }
        let normalizedHint = hint.lowercased()

        if normalizedHint.contains("ns") {
            return value / 1_000_000
        }

        if normalizedHint.contains("us") {
            return value / 1_000
        }

        if normalizedHint.contains("ms") || normalizedHint.contains("duration") || normalizedHint.contains("elapsed") || normalizedHint.contains("latency") {
            return value
        }

        if normalizedHint.contains("start") || normalizedHint.contains("timestamp") || normalizedHint.contains("begin") {
            return value / 1_000_000
        }

        if value > 10_000 {
            return value / 1_000_000
        }

        return value
    }
}
