import Foundation
import InstrumentKitCore

do {
    try InstrumentKitCLI.main(arguments: Array(CommandLine.arguments.dropFirst()))
} catch let error as ExitCodeError {
    fputs("\(error.message)\n", stderr)
    Foundation.exit(error.code)
} catch {
    fputs("instrumentkit failed: \(error.localizedDescription)\n", stderr)
    Foundation.exit(1)
}
