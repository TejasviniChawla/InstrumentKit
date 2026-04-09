import Foundation

public struct TimingSample: Sendable {
    public let elementName: String
    public let path: String
    public let label: String
    public let durationMS: Double?
    public let startMS: Double?
    public let screen: String?
    public let action: String?
    public let updateCount: Int?
    public let attributes: [String: String]

    public init(
        elementName: String,
        path: String,
        label: String,
        durationMS: Double?,
        startMS: Double?,
        screen: String?,
        action: String?,
        updateCount: Int?,
        attributes: [String: String]
    ) {
        self.elementName = elementName
        self.path = path
        self.label = label
        self.durationMS = durationMS
        self.startMS = startMS
        self.screen = screen
        self.action = action
        self.updateCount = updateCount
        self.attributes = attributes
    }
}

public struct ViewBodyStat: Codable, Sendable {
    public let viewName: String
    public let screen: String
    public let sampleCount: Int
    public let hitchCount: Int
    public let averageDurationMS: Double
    public let maxDurationMS: Double
    public let totalDurationMS: Double
}

public struct ScreenReport: Codable, Sendable {
    public let screen: String
    public let hitchCount: Int
    public let frameCount: Int
    public let hitchRate: Double
}

public struct UpdateAlert: Codable, Sendable {
    public let viewName: String
    public let action: String
    public let occurrences: Int
    public let threshold: Int
}

public struct HitchAnalysis: Codable, Sendable {
    public let source: String
    public let deadlineMS: Double
    public let totalFrames: Int
    public let totalHitches: Int
    public let globalHitchRate: Double
    public let screens: [ScreenReport]
    public let topSlowViewBodies: [ViewBodyStat]
    public let updateAlerts: [UpdateAlert]
}

public struct AnalyzeOptions: Sendable {
    public let inputPath: String
    public let deadlineMS: Double
    public let topCount: Int
    public let updateAlertThreshold: Int
    public let failAboveRate: Double?

    public init(
        inputPath: String,
        deadlineMS: Double = 16.67,
        topCount: Int = 3,
        updateAlertThreshold: Int = 20,
        failAboveRate: Double? = nil
    ) {
        self.inputPath = inputPath
        self.deadlineMS = deadlineMS
        self.topCount = topCount
        self.updateAlertThreshold = updateAlertThreshold
        self.failAboveRate = failAboveRate
    }
}

public struct RecordOptions: Sendable {
    public let appPath: String
    public let template: String
    public let timeLimit: String
    public let traceOutputPath: String?
    public let exportOutputPath: String?
    public let device: String?
    public let launchArguments: [String]
    public let deadlineMS: Double
    public let topCount: Int
    public let updateAlertThreshold: Int
    public let failAboveRate: Double?

    public init(
        appPath: String,
        template: String = "Animation Hitches",
        timeLimit: String = "10s",
        traceOutputPath: String? = nil,
        exportOutputPath: String? = nil,
        device: String? = nil,
        launchArguments: [String] = [],
        deadlineMS: Double = 16.67,
        topCount: Int = 3,
        updateAlertThreshold: Int = 20,
        failAboveRate: Double? = nil
    ) {
        self.appPath = appPath
        self.template = template
        self.timeLimit = timeLimit
        self.traceOutputPath = traceOutputPath
        self.exportOutputPath = exportOutputPath
        self.device = device
        self.launchArguments = launchArguments
        self.deadlineMS = deadlineMS
        self.topCount = topCount
        self.updateAlertThreshold = updateAlertThreshold
        self.failAboveRate = failAboveRate
    }
}

public struct ExitCodeError: Error, Sendable {
    public let message: String
    public let code: Int32

    public init(_ message: String, code: Int32 = 1) {
        self.message = message
        self.code = code
    }
}
