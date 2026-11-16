import AppKit
import XCastKit
import Combine
import Foundation

@MainActor
enum BreakBeep {
    private static let sound: NSSound? = {
        let rate = 44_100.0
        let frequency = 988.0
        let beep = 0.14
        let gap = 0.12
        var samples: [Int16] = []
        for index in 0..<3 {
            let count = Int(beep * rate)
            for n in 0..<count {
                let t = Double(n) / rate
                let attack = min(1, Double(n) / (0.008 * rate))
                let release = min(1, Double(count - n) / (0.03 * rate))
                let value = sin(2 * .pi * frequency * t) * 0.55 * attack * release
                samples.append(Int16(value * Double(Int16.max)))
            }
            if index < 2 { samples.append(contentsOf: [Int16](repeating: 0, count: Int(gap * rate))) }
        }
        var data = Data()
        func put32(_ v: UInt32) { var v = v.littleEndian; data.append(Data(bytes: &v, count: 4)) }
        func put16(_ v: UInt16) { var v = v.littleEndian; data.append(Data(bytes: &v, count: 2)) }
        let byteCount = UInt32(samples.count * 2)
        data.append(Data("RIFF".utf8)); put32(36 + byteCount)
        data.append(Data("WAVEfmt ".utf8)); put32(16)
        put16(1); put16(1); put32(UInt32(rate)); put32(UInt32(rate) * 2); put16(2); put16(16)
        data.append(Data("data".utf8)); put32(byteCount)
        for sample in samples { put16(UInt16(bitPattern: sample)) }
        return NSSound(data: data)
    }()

    static var isReady: Bool { (sound?.duration ?? 0) > 0.5 }

    static func play() {
        sound?.stop()
        sound?.play()
    }
}
