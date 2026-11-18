import Foundation
import XCastCore
@testable import AgentsKit

final class TestAgentHost: Sendable {
    let host: ProcessHost
    let endpoint: AgentHostEndpoint

    init() {
        let path = "/tmp/xch-\(UUID().uuidString.prefix(8)).sock"
        let host = ProcessHost(socketPath: path)
        self.host = host
        endpoint = AgentHostEndpoint(socketPath: path) { Thread.detachNewThread { host.serve() } }
    }

    deinit { host.stop() }
}
