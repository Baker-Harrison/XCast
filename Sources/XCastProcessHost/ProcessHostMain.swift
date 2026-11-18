import Foundation
import XCastCore

@main
enum ProcessHostMain {
    static func main() {
        guard let socketPath = CommandLine.arguments.dropFirst().first else { exit(2) }
        ProcessHost(socketPath: socketPath).serve()
        exit(0)
    }
}
