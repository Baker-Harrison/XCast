import Foundation
import XCTest
@testable import MonitorKit
import XCastKit

@MainActor
final class MonitorSelfTests: XCTestCase {
    private func expect(_ cond: @autoclosure () -> Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(cond(), msg, file: file, line: line)
    }

    func testFormat() {
        expect(Fmt.percent(0) == "0%", Fmt.percent(0))
        expect(Fmt.percent(1) == "100%", Fmt.percent(1))
        expect(Fmt.percent(-0.2) == "0%", Fmt.percent(-0.2))
        expect(Fmt.percent(0.124) == "12%", Fmt.percent(0.124))
        expect(Fmt.percent(0.126) == "13%", Fmt.percent(0.126))
        expect(Fmt.percent(0.125, digits: 1) == "12.5%", Fmt.percent(0.125, digits: 1))

        expect(Fmt.bytes(0) == "0 B", Fmt.bytes(0))
        expect(Fmt.bytes(999) == "999 B", Fmt.bytes(999))
        expect(Fmt.bytes(1000) == "1.0 KB", Fmt.bytes(1000))
        expect(Fmt.bytes(999_000) == "999 KB", Fmt.bytes(999_000))
        expect(Fmt.bytes(1_000_000) == "1.0 MB", Fmt.bytes(1_000_000))
        expect(Fmt.bytes(1_500_000_000) == "1.5 GB", Fmt.bytes(1_500_000_000))
        expect(Fmt.bytes(UInt64(9_000_000_000)) == "9.0 GB", Fmt.bytes(UInt64(9_000_000_000)))

        expect(Fmt.memory(0) == "0.0 B", Fmt.memory(0))
        expect(Fmt.memory(50) == "50.0 B", Fmt.memory(50))
        expect(Fmt.memory(500) == "500 B", Fmt.memory(500))
        expect(Fmt.memory(1024) == "1.0 KB", Fmt.memory(1024))
        expect(Fmt.memory(100 * 1024) == "100 KB", Fmt.memory(100 * 1024))
        expect(Fmt.memory(1024 * 1024 * 1024) == "1.00 GB", Fmt.memory(1024 * 1024 * 1024))
        expect(Fmt.memoryShort(4_831_838_208) == "4.5G", Fmt.memoryShort(4_831_838_208))
        expect(Fmt.memoryShort(535 * 1_048_576) == "535M", Fmt.memoryShort(535 * 1_048_576))

        expect(Fmt.rate(0) == "0 B/s", Fmt.rate(0))
        expect(Fmt.rate(999) == "999 B/s", Fmt.rate(999))
        expect(Fmt.rate(1500) == "1.5 KB/s", Fmt.rate(1500))
        expect(Fmt.rate(1500, compact: true) == "1.5 KB", Fmt.rate(1500, compact: true))
        expect(Fmt.rate(1500, bits: true) == "12.0 Kb/s", Fmt.rate(1500, bits: true))
        expect(Fmt.rate(1000, bits: true, compact: true) == "8.0 Kb", Fmt.rate(1000, bits: true, compact: true))

        expect(Fmt.temperature(nil, unit: .celsius) == "—", "nil temp")
        expect(Fmt.temperature(0, unit: .celsius) == "0°", Fmt.temperature(0, unit: .celsius))
        expect(Fmt.temperature(0, unit: .fahrenheit) == "32°", Fmt.temperature(0, unit: .fahrenheit))
        expect(Fmt.temperature(100, unit: .fahrenheit) == "212°", Fmt.temperature(100, unit: .fahrenheit))
        expect(Fmt.temperature(20.4, unit: .celsius, digits: 1) == "20.4°", Fmt.temperature(20.4, unit: .celsius, digits: 1))

        expect(Fmt.duration(0) == "0m", Fmt.duration(0))
        expect(Fmt.duration(59) == "0m", Fmt.duration(59))
        expect(Fmt.duration(60) == "1m", Fmt.duration(60))
        expect(Fmt.duration(3661) == "1h 1m", Fmt.duration(3661))
        expect(Fmt.duration(90061) == "1d 1h 1m", Fmt.duration(90061))
        expect(Fmt.minutes(0) == "0:00", Fmt.minutes(0))
        expect(Fmt.minutes(5) == "0:05", Fmt.minutes(5))
        expect(Fmt.minutes(90) == "1:30", Fmt.minutes(90))
        expect(Fmt.rpm(1200.4) == "1200 rpm", Fmt.rpm(1200.4))
        expect(Fmt.number(1.2, digits: 2) == "1.20", Fmt.number(1.2, digits: 2))

        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        let formatted = TimeFormat.string(stamp, format: "yyyy-MM-dd HH:mm")
        expect(TimeFormat.string(stamp, format: "yyyy-MM-dd HH:mm") == formatted, "formatter cache changed the result")
        expect(!TimeFormat.string(stamp, format: "").isEmpty, "empty format falls back to a clock")
    }

    func testHistory() {
        var h = History(capacity: 3)
        expect(h.values.isEmpty && h.last == 0 && h.peak == 0 && h.average(last: 5) == 0, "empty history")
        h.append(1)
        h.append(2)
        h.append(3)
        h.append(4)
        expect(h.values == [2, 3, 4], "\(h.values)")
        expect(h.last == 4 && h.peak == 4, "last/peak")
        expect(h.average(last: 2) == 3.5, "\(h.average(last: 2))")
        h.append(.nan)
        h.append(.infinity)
        expect(h.values == [4, 0, 0], "non-finite values become 0, got \(h.values)")

        var wide = History()
        expect(wide.capacity == 90, "default capacity")
        for i in 0..<91 { wide.append(Double(i)) }
        expect(wide.values.count == 90 && wide.values.first == 1 && wide.values.last == 90, "capacity trim")
    }

    func testConfig() {
        let fresh = Config()
        expect(fresh.interval == 2, "interval")
        expect(fresh.menuBar.metrics == [.cpu, .memory], "default metrics")
        expect(fresh.menuBar.showIcon && fresh.menuBar.style == .stacked, "menu bar style")
        expect(fresh.alerts.batteryLowEnabled && fresh.alerts.batteryLowThreshold == 15, "battery alert default")
        expect(!fresh.alerts.cpuEnabled && fresh.alerts.cpuThreshold == 90, "cpu alert default")
        expect(!fresh.alerts.memoryEnabled && fresh.alerts.memoryThreshold == 90, "memory alert default")
        expect(!fresh.alerts.tempEnabled && fresh.alerts.tempThreshold == 95, "temp alert default")
        expect(!fresh.alerts.diskEnabled && fresh.alerts.diskFreeThresholdGB == 10, "disk alert default")
        expect(!fresh.alerts.batteryFullEnabled, "battery full default")
        expect(!fresh.weather.enabled && !fresh.weather.useCurrentLocation, "weather default")
        expect(fresh.time.showEvents == false && fresh.time.format == "EEE h:mm a", "time default")
        expect(fresh.network.fetchPublicIP && fresh.network.pingHost == "1.1.1.1" && !fresh.network.useBits, "network default")
        expect(fresh.disk.volumePath == nil && fresh.disk.enabled, "disk default")
        expect(fresh.isEnabled(.battery) == (fresh.battery.enabled && BatteryReader.hasBattery), "battery visibility follows hardware")

        let data = try! JSONEncoder().encode(fresh)
        let round = try! JSONDecoder().decode(Config.self, from: data)
        expect(round == fresh, "config round trip")

        var edited = fresh
        edited.interval = 4.5
        edited.alerts.cpuEnabled = true
        edited.alerts.cpuThreshold = 80
        edited.disk.enabled = false
        edited.menuBar.metrics = [.network, .battery]
        edited.menuBar.style = .inline
        edited.order = [.weather, .cpu]
        edited.network.useBits = true
        edited.tempUnit = .fahrenheit
        let editedData = try! JSONEncoder().encode(edited)
        let editedBack = try! JSONDecoder().decode(Config.self, from: editedData)
        expect(editedBack == edited, "edited config round trip")
        expect(editedBack.orderedModules.first == .weather, "order is preserved")
        expect(Set(editedBack.orderedModules) == Set(ModuleKind.allCases), "missing modules are appended")
        expect(editedBack.orderedModules.contains(.memory), "memory still present")

        var object = try! JSONSerialization.jsonObject(with: editedData) as! [String: Any]
        object["disk"] = "bad"
        object["nope"] = 1
        object["interval"] = 3
        let tolerantData = try! JSONSerialization.data(withJSONObject: object)
        let tolerant = try! JSONDecoder().decode(Config.self, from: tolerantData)
        expect(tolerant.interval == 3, "partial interval")
        expect(tolerant.disk == DiskConfig(), "corrupt disk section falls back, got \(tolerant.disk)")
        expect(tolerant.alerts == edited.alerts, "other sections survive a corrupt disk")
        expect(tolerant.menuBar == edited.menuBar, "menu bar survives")

        let disabledGPU = fresh.setEnabled(.gpu, false)
        expect(!disabledGPU.gpu.enabled && !disabledGPU.isEnabled(.gpu), "setEnabled")
        expect(disabledGPU.cpu.enabled && fresh.gpu.enabled, "setEnabled copies")
    }

    private func enabledAll() -> Set<ModuleKind> {
        [.cpu, .gpu, .memory, .disk, .network, .sensors, .battery, .time]
    }

    private func closedPlan(slowDue: Bool = false, label: Bool = true, hasBattery: Bool = true, alerts: AlertsConfig = AlertsConfig()) -> SamplePlan {
        makeSamplePlan(SampleContext(
            labelVisible: label,
            metrics: [.cpu, .memory],
            alerts: alerts,
            dropdownOpen: false,
            enabled: enabledAll(),
            slowDue: slowDue,
            hasBattery: hasBattery
        ))
    }

    func testPlan() {
        let idle = closedPlan()
        expect(idle.cpu && idle.memory, "menu bar samples cpu and memory")
        expect(!idle.gpu && !idle.disk && !idle.network && !idle.wifi && !idle.processes, "hidden modules stay idle")
        expect(idle.sensors == nil && idle.battery == nil && !idle.volumes, "no sensors or battery on a fast tick")

        let slow = closedPlan(slowDue: true)
        expect(slow.battery == .basic && !slow.disk, "battery alert is the only slow check by default")

        var alerts = AlertsConfig()
        alerts.batteryLowEnabled = false
        alerts.diskEnabled = true
        alerts.cpuEnabled = true
        alerts.tempEnabled = true
        let hidden = makeSamplePlan(SampleContext(
            labelVisible: false,
            metrics: [.cpu, .memory, .gpu],
            alerts: alerts,
            dropdownOpen: false,
            enabled: enabledAll(),
            slowDue: true,
            hasBattery: true
        ))
        expect(hidden.cpu, "cpu alert still samples when the label is hidden")
        expect(!hidden.memory && !hidden.gpu, "hidden label drops metrics that have no alert")
        expect(hidden.sensors == .summary, "temp alert keeps a sensor summary")
        expect(hidden.disk && hidden.volumes && hidden.battery == nil, "disk alert is slow; battery alert is off")

        let open = makeSamplePlan(SampleContext(
            labelVisible: true,
            metrics: [.cpu, .memory],
            alerts: AlertsConfig(),
            dropdownOpen: true,
            enabled: enabledAll(),
            expanded: [.cpu, .sensors],
            slowDue: false,
            hasBattery: true
        ))
        expect(open.cpu && open.memory && open.gpu && open.disk && open.network && open.wifi, "open dropdown samples visible sections")
        expect(open.processes, "expanded cpu lists processes")
        expect(open.sensors == .full, "expanded sensors reads every sensor")
        expect(open.battery == .basic, "battery section is collapsed")
        expect(!open.volumes || open.disk, "volumes follow disk")

        let noBattery = makeSamplePlan(SampleContext(
            dropdownOpen: true,
            enabled: enabledAll(),
            expanded: [.battery],
            hasBattery: false
        ))
        expect(noBattery.battery == nil, "desktops skip the battery reader")

        let everything = makeSamplePlan(SampleContext(sampleEverything: true, hasBattery: true))
        expect(everything.needsSample && everything.sensors == .full && everything.battery == .full && everything.processes && everything.wifi, "snapshot mode")
        let everythingDesktop = makeSamplePlan(SampleContext(sampleEverything: true, hasBattery: false))
        expect(everythingDesktop.battery == nil && everythingDesktop.cpu, "snapshot mode without a battery")

        let menuTemps = makeSamplePlan(SampleContext(
            labelVisible: true,
            metrics: [.cpuTemp, .fan],
            alerts: { var a = AlertsConfig(); a.batteryLowEnabled = false; return a }(),
            dropdownOpen: false,
            enabled: [],
            hasBattery: true
        ))
        expect(menuTemps.sensors == .summary && menuTemps.cpu == false && menuTemps.battery == nil, "temp metrics sample a summary only")
    }

    private func fire(_ alerts: AlertsConfig, _ input: AlertInput, state: inout AlertState, now: Date, unit: TempUnit = .celsius) -> [AlertNotification] {
        AlertEngine.evaluate(alerts: alerts, unit: unit, input: input, state: &state, now: now)
    }

    func testAlerts() {
        var quiet = AlertsConfig()
        quiet.batteryLowEnabled = false
        var state = AlertState()
        let hot = AlertInput(cpuAveragePercent: 99, memoryUsagePercent: 99, memoryPressureName: "Critical", cpuTemp: 100, battery: {
            var b = BatterySample(); b.present = true; b.percent = 0.05; return b
        }(), diskFreeBytes: 1_000_000_000, diskName: "Macintosh HD")
        expect(fire(quiet, hot, state: &state, now: Date()).isEmpty, "disabled alerts stay quiet")
        expect(state.active.isEmpty, "disabled alerts do not latch")

        var cpu = AlertsConfig()
        cpu.batteryLowEnabled = false
        cpu.cpuEnabled = true
        cpu.cpuThreshold = 90
        state = AlertState()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var high = AlertInput(cpuAveragePercent: 95)
        var notes = fire(cpu, high, state: &state, now: t0)
        expect(notes.count == 1 && notes[0].title == "High CPU usage", "cpu title")
        expect(notes[0].body == "CPU usage has been at 95% for a while.", notes.first?.body ?? "")
        notes = fire(cpu, high, state: &state, now: t0.addingTimeInterval(10))
        expect(notes.isEmpty && state.active.contains("cpu"), "still high does not re-fire")
        high.cpuAveragePercent = 85
        notes = fire(cpu, high, state: &state, now: t0.addingTimeInterval(20))
        expect(notes.isEmpty && state.active.contains("cpu"), "hysteresis band stays latched")
        high.cpuAveragePercent = 79
        notes = fire(cpu, high, state: &state, now: t0.addingTimeInterval(30))
        expect(notes.isEmpty && !state.active.contains("cpu"), "clear below threshold-10")
        high.cpuAveragePercent = 95
        notes = fire(cpu, high, state: &state, now: t0.addingTimeInterval(40))
        expect(notes.isEmpty && state.active.contains("cpu"), "cooldown suppresses a re-fire")
        high.cpuAveragePercent = 10
        _ = fire(cpu, high, state: &state, now: t0.addingTimeInterval(50))
        high.cpuAveragePercent = 96
        notes = fire(cpu, high, state: &state, now: t0.addingTimeInterval(15 * 60 + 1))
        expect(notes.count == 1, "fires again after the cooldown")

        var memory = AlertsConfig()
        memory.batteryLowEnabled = false
        memory.memoryEnabled = true
        memory.memoryThreshold = 90
        state = AlertState()
        notes = fire(memory, AlertInput(memoryUsagePercent: 92, memoryPressureName: "Warning"), state: &state, now: t0)
        expect(notes.count == 1, "memory fires")
        expect(notes[0].body == "92% of memory is in use (pressure: Warning).", notes.first?.body ?? "")
        notes = fire(memory, AlertInput(memoryUsagePercent: 86, memoryPressureName: "Warning"), state: &state, now: t0)
        expect(state.active.contains("mem"), "memory hysteresis")
        notes = fire(memory, AlertInput(memoryUsagePercent: 84), state: &state, now: t0)
        expect(!state.active.contains("mem"), "memory clears 5 points under the threshold")

        var temp = AlertsConfig()
        temp.batteryLowEnabled = false
        temp.tempEnabled = true
        temp.tempThreshold = 95
        state = AlertState()
        notes = fire(temp, AlertInput(cpuTemp: nil), state: &state, now: t0)
        expect(notes.isEmpty, "missing temperature does not alert")
        notes = fire(temp, AlertInput(cpuTemp: 100), state: &state, now: t0, unit: .fahrenheit)
        expect(notes.count == 1 && notes[0].body == "CPU temperature is 212°.", notes.first?.body ?? "")

        var low = AlertsConfig()
        low.batteryLowEnabled = true
        low.batteryLowThreshold = 15
        state = AlertState()
        var battery = BatterySample()
        battery.present = true
        battery.percent = 0.15
        battery.isPluggedIn = false
        notes = fire(low, AlertInput(battery: battery), state: &state, now: t0)
        expect(notes.count == 1 && notes[0].title == "Battery low" && notes[0].body == "15% remaining.", notes.first?.body ?? "")
        battery.isPluggedIn = true
        notes = fire(low, AlertInput(battery: battery), state: &state, now: t0)
        expect(!state.active.contains("batlow"), "plugging in clears the low-battery alert")

        var full = AlertsConfig()
        full.batteryLowEnabled = false
        full.batteryFullEnabled = true
        state = AlertState()
        battery.percent = 1
        battery.isPluggedIn = true
        notes = fire(full, AlertInput(battery: battery), state: &state, now: t0)
        expect(notes.count == 1 && notes[0].body == "Your battery is fully charged.", "full battery")
        battery.percent = 0.94
        _ = fire(full, AlertInput(battery: battery), state: &state, now: t0)
        expect(!state.active.contains("batfull"), "full alert clears under 95%")

        var absent = BatterySample()
        absent.present = false
        absent.percent = 0
        state = AlertState()
        notes = fire(low, AlertInput(battery: absent), state: &state, now: t0)
        expect(notes.isEmpty, "no internal battery, no battery alert")

        var disk = AlertsConfig()
        disk.batteryLowEnabled = false
        disk.diskEnabled = true
        disk.diskFreeThresholdGB = 10
        state = AlertState()
        notes = fire(disk, AlertInput(diskFreeBytes: 9_000_000_000, diskName: "Macintosh HD"), state: &state, now: t0)
        expect(notes.count == 1, "disk fires")
        expect(notes[0].title == "Startup disk almost full", notes[0].title)
        expect(notes[0].body == "Only 9.0 GB free on Macintosh HD.", notes[0].body)
        notes = fire(disk, AlertInput(diskFreeBytes: 11_000_000_000, diskName: "Macintosh HD"), state: &state, now: t0)
        expect(state.active.contains("disk"), "disk hysteresis band")
        notes = fire(disk, AlertInput(diskFreeBytes: 13_000_000_000, diskName: "Macintosh HD"), state: &state, now: t0)
        expect(!state.active.contains("disk"), "disk clears above 1.2x the threshold")
        notes = fire(disk, AlertInput(diskFreeBytes: nil), state: &state, now: t0)
        expect(notes.isEmpty, "missing volume does not alert")
    }

    func testHealth() {
        func cpuStatus(_ values: [Double]) -> RowStatus {
            let store = CPUStore()
            var history = History()
            for value in values { history.append(value) }
            store.total = history
            return Health.cpu(store)
        }
        expect(cpuStatus([0.9, 0.9, 0.9, 0.9, 0.9]) == .bad, "cpu bad")
        expect(cpuStatus([0.75, 0.75, 0.75, 0.75, 0.75]) == .warn, "cpu warn")
        expect(cpuStatus([0.74, 0.74, 0.74, 0.74, 0.74]) == .ok, "cpu ok")

        var memory = MemorySample()
        memory.pressureLevel = 4
        expect(Health.memory(memory) == .bad && memory.pressureName == "Critical", "memory critical")
        memory.pressureLevel = 2
        expect(Health.memory(memory) == .warn && memory.pressureName == "Warning", "memory warning")
        memory.pressureLevel = 1
        expect(Health.memory(memory) == .ok && memory.pressureName == "Normal", "memory normal")

        expect(Health.temperature(nil) == .ok && Health.temperatureWord(nil) == "", "no temp")
        expect(Health.temperature(84.9) == .ok && Health.temperatureWord(69.9) == "Normal", "cool")
        expect(Health.temperature(85) == .warn && Health.temperatureWord(70) == "Warm", "warm")
        expect(Health.temperatureWord(85) == "Hot", "hot word")
        expect(Health.temperature(95) == .bad && Health.temperatureWord(95) == "Very hot", "very hot")

        var battery = BatterySample()
        battery.present = true
        battery.isPluggedIn = true
        battery.percent = 0.01
        expect(Health.battery(battery) == .ok, "plugged in is fine")
        battery.isPluggedIn = false
        battery.percent = 0.09
        expect(Health.battery(battery) == .bad, "battery bad")
        battery.percent = 0.10
        expect(Health.battery(battery) == .warn, "battery warn")
        battery.percent = 0.20
        expect(Health.battery(battery) == .ok, "battery ok")
        battery.present = false
        battery.percent = 0
        expect(Health.battery(battery) == .ok, "no battery")

        func volume(total: UInt64, available: UInt64) -> VolumeInfo {
            VolumeInfo(path: "/", name: "Macintosh HD", total: total, available: available, isInternal: true, isEjectable: false, isRoot: true, format: "APFS")
        }
        let tb: UInt64 = 1_000_000_000_000
        expect(Health.disk(nil) == .ok, "no disk")
        expect(Health.disk(volume(total: tb, available: tb / 5)) == .ok, "20% of 1 TB")
        expect(Health.disk(volume(total: tb, available: tb * 8 / 100)) == .warn, "8% free")
        expect(Health.disk(volume(total: tb, available: tb * 4 / 100)) == .bad, "4% free")
        expect(Health.disk(volume(total: 40_000_000_000, available: 20_000_000_000)) == .warn, "20 GB free")
        expect(Health.disk(volume(total: 100_000_000_000, available: 9_000_000_000)) == .bad, "9 GB free")

        let services = MonitorServices(context: .sandboxed("monitor-health"), moduleID: "monitor")
        expect(Health.issues(kinds: [], services: services).isEmpty, "no sections, no issues")
    }

    func testParsers() {
        expect(NetworkReader.parsePingLatency("64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=12.345 ms") == 12.345, "ping")
        expect(NetworkReader.parsePingLatency("time=0.5 ms") == 0.5, "short ping")
        expect(NetworkReader.parsePingLatency("Request timeout") == nil, "timeout")
        expect(NetworkReader.parsePingLatency("time=") == nil, "empty time")

        let nettop = """
        ,bytes_in,bytes_out
        foo.1,0,0
        ,bytes_in,bytes_out
        Safari.123,100,50
        helper.5,0,0
        foo.bar.12,10,0
        bad,1,1
        """
        let rows = NetworkReader.parseNettop(nettop)
        expect(rows.count == 2, "\(rows)")
        expect(rows[0].name == "Safari" && rows[0].pid == 123 && rows[0].inRate == 100 && rows[0].outRate == 50, "top row")
        expect(rows[1].name == "foo.bar" && rows[1].pid == 12 && rows[1].inRate == 10, "dotted name")
        expect(NetworkReader.parseNettop(",bytes_in,bytes_out\nonly.1,1,1\n").isEmpty, "one header is not the delta block")
        expect(NetworkReader.parseNettop("").isEmpty, "empty nettop")
    }

    func testSMC() {
        expect(SMC.decode(type: "flt ", size: 4, bytes: [0x00, 0x00, 0x80, 0x3f]) == 1, "float 1")
        expect(SMC.decode(type: "flt ", size: 2, bytes: [0, 0]) == nil, "short float")
        expect(SMC.decode(type: "ui8 ", size: 1, bytes: [5]) == 5, "ui8")
        expect(SMC.decode(type: "char", size: 1, bytes: [65]) == 65, "char")
        expect(SMC.decode(type: "ui16", size: 2, bytes: [0x01, 0x00]) == 256, "ui16")
        expect(SMC.decode(type: "ui32", size: 4, bytes: [0x00, 0x00, 0x01, 0x00]) == 256, "ui32")
        expect(SMC.decode(type: "si8 ", size: 1, bytes: [0xff]) == -1, "si8")
        expect(SMC.decode(type: "si16", size: 2, bytes: [0xff, 0xff]) == -1, "si16")
        expect(SMC.decode(type: "sp78", size: 2, bytes: [0x01, 0x00]) == 1, "sp78")
        expect(SMC.decode(type: "fp88", size: 2, bytes: [0x02, 0x00]) == 2, "fp88")
        expect(SMC.decode(type: "sp78", size: 2, bytes: [0xff, 0xff]) == -1 / 256.0, "negative fixed")
        expect(SMC.decode(type: "????", size: 2, bytes: [1, 2]) == nil, "unknown")
    }

    func testTiming() {
        expect(SamplerTiming.interval(2) == 2, "interval")
        expect(SamplerTiming.interval(0.1) == 0.5, "clamp")
        expect(SamplerTiming.interval(0.5) == 0.5, "floor")
        expect(SamplerTiming.tolerance(2) == 0.5, "tolerance")
    }

    func testVolumes() {
        let root = VolumeInfo(path: "/", name: "Macintosh HD", total: 1000, available: 400, isInternal: true, isEjectable: false, isRoot: true, format: "APFS")
        let ext = VolumeInfo(path: "/Volumes/Ext", name: "Ext", total: 500, available: 100, isInternal: false, isEjectable: true, isRoot: false, format: "APFS")
        expect(root.used == 600 && root.usage == 0.6, "usage")
        var sample = DiskSample(volumes: [ext, root])
        expect(sample.volume(for: nil)?.path == "/", "default volume is the startup disk")
        expect(sample.volume(for: "/Volumes/Ext")?.name == "Ext", "explicit volume")
        expect(sample.volume(for: "/missing")?.isRoot == true, "unknown path falls back to startup")
        sample.volumes = [ext]
        expect(sample.volume(for: nil)?.path == "/Volumes/Ext", "first volume when nothing is root")
        expect(DiskSample().volume(for: nil) == nil, "no volumes")
    }

    func testWeatherAndLabels() {
        expect(WeatherCode.symbol(0, isDay: true) == "sun.max.fill", "clear day")
        expect(WeatherCode.symbol(0, isDay: false) == "moon.stars.fill", "clear night")
        expect(WeatherCode.symbol(3) == "cloud.fill", "overcast")
        expect(WeatherCode.symbol(61) == "cloud.rain.fill", "rain")
        expect(WeatherCode.symbol(95) == "cloud.bolt.rain.fill", "storm")
        expect(WeatherCode.symbol(1234) == "cloud.fill", "unknown code")
        expect(WeatherCode.description(0) == "Clear", "clear")
        expect(WeatherCode.description(2) == "Partly Cloudy", "partly")
        expect(WeatherCode.description(95) == "Thunderstorm", "storm text")
        expect(WeatherCode.description(-1) == "—", "unknown text")

        expect(ModuleKind.disk.title == "Disks" && ModuleKind.sensors.title == "Sensors", "section titles")
        expect(ModuleKind.memory.symbol == "memorychip", "symbol")
        expect(MenuMetric.cpu.title == "CPU usage" && MenuMetric.memory.title == "Memory usage", "metric titles")
        expect(MenuMetric.cpu.module == .cpu && MenuMetric.memory.module == .memory, "cpu/memory modules")
        expect(MenuMetric.gpu.module == .gpu && MenuMetric.disk.module == .disk && MenuMetric.network.module == .network, "modules")
        expect(MenuMetric.cpuTemp.module == .sensors && MenuMetric.gpuTemp.module == .sensors, "temps")
        expect(MenuMetric.fan.module == .sensors && MenuMetric.power.module == .sensors, "fan/power")
        expect(MenuMetric.battery.module == .battery && MenuMetric.time.module == .time && MenuMetric.weather.module == .weather, "other modules")
        expect(MenuMetric.cpu.caption == "CPU" && MenuMetric.memory.caption == "MEM" && MenuMetric.network.caption == "NET", "captions")

        var charging = BatterySample()
        charging.percent = 0.5
        charging.isCharging = true
        expect(charging.symbol == "battery.100percent.bolt", charging.symbol)
        expect(charging.stateText == "Charging", charging.stateText)
        var full = BatterySample()
        full.percent = 1
        full.isPluggedIn = true
        full.isCharged = true
        expect(full.stateText == "Fully Charged", full.stateText)
        var draining = BatterySample()
        draining.percent = 0.1
        expect(draining.symbol == "battery.0percent", draining.symbol)
        expect(draining.stateText == "On Battery", draining.stateText)
    }

    func testMenuSignature() {
        var config = Config()
        config.menuBar.metrics = [.cpu, .memory]
        config.alerts.batteryLowEnabled = true
        config.alerts.cpuEnabled = false
        let fast = makeSamplePlan(SampleContext(
            labelVisible: true, metrics: config.menuBar.metrics, alerts: config.alerts,
            dropdownOpen: false, enabled: [.cpu, .memory], slowDue: false, hasBattery: true
        ))
        expect(!alertsNeedPublish(plan: fast, alerts: config.alerts), "cpu/memory tick does not need the alert path")
        var slowAlerts = config.alerts
        slowAlerts.cpuEnabled = true
        expect(alertsNeedPublish(plan: fast, alerts: slowAlerts), "cpu alert publishes")

        var low = CPUSample(); low.user = 0.121
        var alsoLow = CPUSample(); alsoLow.user = 0.124
        var higher = CPUSample(); higher.user = 0.126
        let memory = MemorySample()
        let base = MenuBarRenderer.Readings(cpu: low, memory: memory)
        let same = MenuBarRenderer.Readings(cpu: alsoLow, memory: memory)
        let changed = MenuBarRenderer.Readings(cpu: higher, memory: memory)
        expect(MenuBarRenderer.sampleCells(config: config, readings: base) == MenuBarRenderer.sampleCells(config: config, readings: same),
               "12.1% and 12.4% both display as 12%")
        expect(MenuBarRenderer.sampleCells(config: config, readings: base) != MenuBarRenderer.sampleCells(config: config, readings: changed),
               "12.6% displays as 13%")
        var pressured = memory
        pressured.pressureLevel = 4
        let bad = MenuBarRenderer.Readings(cpu: low, memory: pressured)
        expect(MenuBarRenderer.sampleCells(config: config, readings: base) != MenuBarRenderer.sampleCells(config: config, readings: bad),
               "memory pressure changes the menu tint")
    }

    func testStatusItemSettingDefaultsOnAndSurvivesOldConfigs() throws {
        XCTAssertTrue(Config().statusItem)
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config())) as! [String: Any]
        object.removeValue(forKey: "statusItem")
        object["interval"] = 5
        let old = try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(old.statusItem, "configs from the standalone app have no statusItem key")
        XCTAssertEqual(old.interval, 5)
        var off = Config()
        off.statusItem = false
        XCTAssertFalse(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(off)).statusItem)
    }

    func testNaturalQueriesFindMetrics() {
        XCTAssertEqual(MonitorModule.metricIDs(for: "ram"), ["memory"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "CPU"), ["cpu"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "temp"), ["temperature"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "bat"), ["battery"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "wifi"), ["network"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "what's my ip?"), ["ip"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "ip"), ["ip"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "weat"), ["weather"])
        XCTAssertEqual(MonitorModule.metricIDs(for: "  disk space "), ["disk"])
        XCTAssertTrue(MonitorModule.metricIDs(for: "c").isEmpty)
        XCTAssertTrue(MonitorModule.metricIDs(for: "safari").isEmpty)
        XCTAssertTrue(MonitorModule.metricIDs(for: "in").isEmpty, "two letters only match whole words")
    }

    func testLabelIsHiddenWithoutAStatusItem() {
        let services = MonitorServices(context: .sandboxed("monitor-label"), moduleID: "monitor")
        XCTAssertFalse(services.renderer.isLabelVisible, "no status item means no menu bar sampling")
    }
}

final class ProcessReaderTests: XCTestCase {
    func testSampleListsOwnProcessWithoutSpawning() {
        let rows = ProcessReader().sample()
        let me = rows.first { $0.pid == getpid() }
        XCTAssertNotNil(me)
        XCTAssertGreaterThan(me?.memory ?? 0, 0)
        XCTAssertGreaterThan(rows.count, 10)
    }
}
