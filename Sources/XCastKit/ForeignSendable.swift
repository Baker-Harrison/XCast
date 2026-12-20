import ApplicationServices
import CoreFoundation

extension AXUIElement: @retroactive @unchecked Sendable {}
extension AXObserver: @retroactive @unchecked Sendable {}
extension CFMachPort: @retroactive @unchecked Sendable {}
extension CFRunLoopSource: @retroactive @unchecked Sendable {}
extension CFRunLoop: @retroactive @unchecked Sendable {}
