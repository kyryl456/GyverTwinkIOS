import Foundation
import Combine
import Darwin
import Network

struct TwinkDevice: Identifiable, Codable {
    let id: String
    let ip: String
    var name: String
    var settings: TwinkSettings?
    var selectedEffect: Int = 0
    var effectSettings: EffectSettings = .init()
    var favoriteEffects: [Int] = []
}

struct TwinkSettings: Codable {
    var ledCount: Int
    var isOn: Bool
    var brightness: Int
    var autoChange: Bool
    var randomChange: Bool
    var changePeriod: Int
    var timerEnabled: Bool
    var timerMinutes: Int
}

struct EffectSettings: Codable {
    var favorite = false
    var scale = 50
    var speed = 150
}

@MainActor
final class GyverTwinkController: ObservableObject {
    @Published var devices: [TwinkDevice] = []
    @Published var selectedDeviceID: String?
    @Published var isSearching = false
    @Published var status = "Ready to connect"
    @Published var lastError: String?
    @Published var diagnosticLog: [String] = []

    private let queue = DispatchQueue(label: "gyvertwink.udp", qos: .userInitiated)
    private let port: UInt16 = 8888
    private let savedDevicesKey = "GyverTwink.savedDevices"
    private let savedSelectedKey = "GyverTwink.selectedDevice"
    private var reconnectTimer: Timer?
    private let networkMonitor = NWPathMonitor()
    private let networkQueue = DispatchQueue(label: "gyvertwink.network")
    @Published var networkStatus = "Checking local network"

    var selectedDevice: TwinkDevice? {
        devices.first { $0.id == selectedDeviceID }
    }

    init() {
        loadSavedDevices()
        startNetworkMonitoring()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.selectedDeviceID != nil { self.refreshSelected() }
            }
        }
    }

    deinit {
        reconnectTimer?.invalidate()
        networkMonitor.cancel()
    }

    func discover() {
        guard !isSearching else { return }
        isSearching = true
        status = "Searching local network…"
        lastError = nil
        queue.async { [weak self] in
            let found = Self.performDiscovery(port: self?.port ?? 8888)
            DispatchQueue.main.async {
                guard let self else { return }
                var merged = self.loadSavedDeviceModels()
                for foundDevice in found {
                    if let index = merged.firstIndex(where: { $0.id == foundDevice.id }) {
                        merged[index].settings = foundDevice.settings
                        merged[index].selectedEffect = foundDevice.selectedEffect
                    } else {
                        merged.append(foundDevice)
                    }
                }
                self.devices = merged
                self.persistDevices()
                if self.selectedDeviceID == nil || !found.contains(where: { $0.id == self.selectedDeviceID }) {
                    self.selectedDeviceID = found.first?.id
                }
                self.isSearching = false
                self.status = found.isEmpty ? "No GyverTwink controllers found" : "Found \(found.count) controller(s)"
                if found.isEmpty {
                    self.lastError = "No controller responded. Check Wi-Fi, Local Network permission, and UDP port 8888."
                }
            }
        }
    }

    func addManualDevice(ip: String) {
        let normalized = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIPv4(normalized) else {
            lastError = "Enter a valid IPv4 address."
            return
        }
        appendOrSelectDevice(ip: normalized)
        queue.async { [weak self] in
            guard let settings = Self.readSettings(ip: normalized, port: self?.port ?? 8888) else {
                DispatchQueue.main.async {
                    self?.lastError = "Could not reach GyverTwink at \(normalized):8888"
                }
                return
            }
            DispatchQueue.main.async {
                guard let self, let index = self.devices.firstIndex(where: { $0.id == normalized }) else { return }
                self.devices[index].settings = settings
                self.selectedDeviceID = normalized
                self.status = "Connected · \(normalized)"
                self.persistDevices()
                self.selectEffect(0)
            }
        }
    }

    func removeDevice(_ id: String) {
        devices.removeAll { $0.id == id }
        if selectedDeviceID == id { selectedDeviceID = devices.first?.id }
        persistDevices()
    }

    func renameDevice(_ id: String, name: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "GyverTwink"
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        persistDevices()
    }

    func toggleFavoriteEffect(_ effect: Int) {
        guard let deviceIndex = devices.firstIndex(where: { $0.id == selectedDeviceID }) else { return }
        var favorites = devices[deviceIndex].favoriteEffects
        if let index = favorites.firstIndex(of: effect) { favorites.remove(at: index) }
        else { favorites.append(effect) }
        favorites.sort()
        devices[deviceIndex].favoriteEffects = favorites
        persistDevices()
        setEffectFavorite(favorites.contains(effect))
    }

    private func appendOrSelectDevice(ip: String) {
        if devices.contains(where: { $0.id == ip }) {
            selectedDeviceID = ip
        } else {
            devices.append(TwinkDevice(id: ip, ip: ip, name: "GyverTwink \(ip)", settings: nil))
            selectedDeviceID = ip
            persistDevices()
        }
    }

    private func isValidIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { Int($0).flatMap { (0...255).contains($0) } == true }
    }

    private func loadSavedDeviceModels() -> [TwinkDevice] {
        if let data = UserDefaults.standard.data(forKey: savedDevicesKey),
           let saved = try? JSONDecoder().decode([TwinkDevice].self, from: data) {
            return saved
        }
        return []
    }

    private func loadSavedDevices() {
        devices = loadSavedDeviceModels()
        selectedDeviceID = UserDefaults.standard.string(forKey: savedSelectedKey)
        if selectedDeviceID == nil || !devices.contains(where: { $0.id == selectedDeviceID }) {
            selectedDeviceID = devices.first?.id
        }
        if let id = selectedDeviceID { status = "Saved controller · \(id)" }
    }

    private func persistDevices() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: savedDevicesKey)
        }
        UserDefaults.standard.set(selectedDeviceID, forKey: savedSelectedKey)
    }

    private func startNetworkMonitoring() {
        networkMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                if path.status == .satisfied {
                    self.networkStatus = path.usesInterfaceType(.wifi)
                        ? "Connected by Wi-Fi"
                        : "Connected, but no Wi-Fi interface"
                } else {
                    self.networkStatus = "No local network connection"
                }
            }
        }
        networkMonitor.start(queue: networkQueue)
    }

    func refreshSelected() {
        guard let id = selectedDeviceID else { return }
        queue.async { [weak self] in
            guard let settings = Self.readSettings(ip: id, port: 8888) else {
                DispatchQueue.main.async { self?.lastError = "Controller \(id) is offline or unreachable." }
                return
            }
            DispatchQueue.main.async {
                guard let self, let index = self.devices.firstIndex(where: { $0.id == id }) else { return }
                self.devices[index].settings = settings
                self.status = "Connected · \(id)"
                self.lastError = nil
                self.persistDevices()
                self.selectEffect(0)
            }
        }
    }

    func selectDevice(_ id: String) {
        selectedDeviceID = id
        persistDevices()
        refreshSelected()
    }

    func setPower(_ enabled: Bool) { sendSetting(index: 1, value: enabled ? 1 : 0) }
    func setBrightness(_ value: Int) { sendSetting(index: 2, value: value) }
    func setAutoChange(_ enabled: Bool) { sendSetting(index: 3, value: enabled ? 1 : 0) }
    func setRandomChange(_ enabled: Bool) { sendSetting(index: 4, value: enabled ? 1 : 0) }
    func setChangePeriod(_ value: Int) { sendSetting(index: 5, value: value) }
    func nextEffect() { sendRaw([2, 6]) }
    func setTimerEnabled(_ enabled: Bool) { sendSetting(index: 7, value: enabled ? 1 : 0) }
    func setTimerMinutes(_ value: Int) { sendSetting(index: 8, value: value) }

    func setLEDCount(_ count: Int) {
        let safe = max(1, min(500, count))
        sendRaw([2, 0, safe / 100, safe % 100])
    }

    func startCalibration() { sendCalibrationPacket([3, 0]) }

    func calibrateLED(index: Int, x: Int, y: Int) {
        guard let payload = GyverTwinkCalibrationProtocol.stepPayload(index: index, x: x, y: y) else {
            NSLog("GyverTwink calibration: rejected out-of-range LED coordinate/index")
            return
        }
        sendCalibrationPacket(payload)
    }

    func finishCalibration() { sendCalibrationPacket([3, 2]) }

    private func sendCalibrationPacket(_ payload: [Int]) {
        guard let id = selectedDeviceID else { return }
        queue.async {
            Self.sendOnly(ip: id, port: 8888, payload: payload)
            usleep(15_000)
            Self.sendOnly(ip: id, port: 8888, payload: payload)
        }
    }

    func selectEffect(_ effect: Int) {
        guard let id = selectedDeviceID else { return }
        let safe = max(0, min(21, effect))
        queue.async { [weak self] in
            guard let reply = Self.exchange(ip: id, port: 8888, payload: [4, 0, safe]), reply.count >= 4, reply[0] == 4 else { return }
            let settings = EffectSettings(favorite: reply[1] != 0, scale: Int(reply[2]), speed: Int(reply[3]))
            DispatchQueue.main.async {
                guard let self, let index = self.devices.firstIndex(where: { $0.id == id }) else { return }
                self.devices[index].selectedEffect = safe
                self.devices[index].effectSettings = settings
            }
        }
    }

    func setEffectFavorite(_ value: Bool) { setEffectParameter(index: 1, value: value ? 1 : 0) }
    func setEffectScale(_ value: Int) { setEffectParameter(index: 2, value: value) }
    func setEffectSpeed(_ value: Int) { setEffectParameter(index: 3, value: value) }

    private func setEffectParameter(index: Int, value: Int) {
        guard let id = selectedDeviceID else { return }
        sendRaw([4, index, max(0, min(255, value))])
        if let deviceIndex = devices.firstIndex(where: { $0.id == id }) {
            switch index {
            case 1: devices[deviceIndex].effectSettings.favorite = value != 0
            case 2: devices[deviceIndex].effectSettings.scale = value
            case 3: devices[deviceIndex].effectSettings.speed = value
            default: break
            }
        }
    }

    private func sendSetting(index: Int, value: Int) { sendRaw([2, index, max(0, min(255, value))]) }

    private func sendRaw(_ payload: [Int]) {
        guard let id = selectedDeviceID else { return }
        queue.async { _ = Self.exchange(ip: id, port: 8888, payload: payload) }
        if let index = devices.firstIndex(where: { $0.id == id }) {
            if index < devices.count, var settings = devices[index].settings {
                let command = payload.count > 1 && payload[0] == 2 ? payload[1] : -1
                switch command {
                case 1: settings.isOn = valueOf(payload) != 0
                case 2: settings.brightness = valueOf(payload)
                case 3: settings.autoChange = valueOf(payload) != 0
                case 4: settings.randomChange = valueOf(payload) != 0
                case 5: settings.changePeriod = valueOf(payload)
                case 7: settings.timerEnabled = valueOf(payload) != 0
                case 8: settings.timerMinutes = valueOf(payload)
                default: break
                }
                devices[index].settings = settings
            }
        }
    }

    private func valueOf(_ payload: [Int]) -> Int { payload.count > 2 ? payload[2] : 0 }

    nonisolated private static func performDiscovery(port: UInt16) -> [TwinkDevice] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        let broadcastAddresses = ipv4BroadcastAddresses()
        let request: [UInt8] = [0x47, 0x54, 0]
        var sentTo: [String] = []
        for broadcast in broadcastAddresses {
            var target = sockaddr_in()
            target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            target.sin_family = sa_family_t(AF_INET)
            target.sin_port = port.bigEndian
            guard broadcast.withCString({ inet_aton($0, &target.sin_addr) }) != 0 else { continue }
            sentTo.append(broadcast)
            for _ in 0..<2 {
                withUnsafePointer(to: &target) { targetPointer in
                    targetPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                        request.withUnsafeBytes { buffer in
                            _ = sendto(fd, buffer.baseAddress, request.count, 0, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
                usleep(15_000)
            }
        }

        logDiscovery("UDP scan sent to: \(sentTo.joined(separator: ", "))")
        let deadline = Date().addingTimeInterval(2.5)
        var results: [String: TwinkDevice] = [:]
        while Date() < deadline {
            var buffer = [UInt8](repeating: 0, count: 64)
            var source = sockaddr_in()
            var sourceLength = socklen_t(MemoryLayout<sockaddr_in>.size)
            let received = withUnsafeMutablePointer(to: &source) { sourcePointer in
                sourcePointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                    buffer.withUnsafeMutableBytes { bytes in
                        recvfrom(fd, bytes.baseAddress, bytes.count, 0, socketAddress, &sourceLength)
                    }
                }
            }
            if received < 4 { continue }
            guard buffer[0] == 0x47, buffer[1] == 0x54, buffer[2] == 0 else { continue }
            var address = source.sin_addr
            var ipBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &address, &ipBuffer, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let ip = String(cString: ipBuffer)
            guard ip != "0.0.0.0" else { continue }
            if results[ip] == nil {
                logDiscovery("GT discovery reply from \(ip)")
                results[ip] = TwinkDevice(id: ip, ip: ip, name: "GyverTwink \(ip)", settings: readSettings(ip: ip, port: port))
            }
        }
        for ip in results.keys.sorted() { logDiscovery("Added discovery result \(ip)") }
        return results.values.sorted { $0.ip.localizedStandardCompare($1.ip) == .orderedAscending }
    }

    nonisolated private static func ipv4BroadcastAddresses() -> [String] {
        var addresses = Set<String>()
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else {
            addresses.insert("255.255.255.255")
            return Array(addresses)
        }
        defer { freeifaddrs(interfaces) }

        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = current {
            let flags = Int32(interface.pointee.ifa_flags)
            if (flags & (IFF_UP | IFF_RUNNING)) != 0,
               (flags & IFF_LOOPBACK) == 0,
               let address = interface.pointee.ifa_addr,
               address.pointee.sa_family == sa_family_t(AF_INET),
               let mask = interface.pointee.ifa_netmask {
                var ipAddress = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                var maskAddress = UnsafeRawPointer(mask).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                var ipBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                var maskBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &ipAddress, &ipBuffer, socklen_t(INET_ADDRSTRLEN)) != nil,
                   inet_ntop(AF_INET, &maskAddress, &maskBuffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: ipBuffer).split(separator: ".").compactMap { Int($0) }
                    let netmask = String(cString: maskBuffer).split(separator: ".").compactMap { Int($0) }
                    if ip.count == 4, netmask.count == 4 {
                        let broadcast = zip(ip, netmask).map { octet, maskOctet in
                            octet | (maskOctet ^ 255)
                        }
                        addresses.insert(broadcast.map(String.init).joined(separator: "."))
                    }
                }
            }
            current = interface.pointee.ifa_next
        }
        addresses.insert("255.255.255.255")
        return Array(addresses).sorted()
    }

    nonisolated private static func logDiscovery(_ message: String) {
        NSLog("GyverTwink discovery: %@", message)
    }

    nonisolated private static func readSettings(ip: String, port: UInt16) -> TwinkSettings? {
        guard let reply = exchange(ip: ip, port: port, payload: [1]), reply.count >= 10, reply[0] == 1 else { return nil }
        return TwinkSettings(
            ledCount: Int(reply[1]) * 100 + Int(reply[2]),
            isOn: reply[3] != 0,
            brightness: Int(reply[4]),
            autoChange: reply[5] != 0,
            randomChange: reply[6] != 0,
            changePeriod: Int(reply[7]),
            timerEnabled: reply[8] != 0,
            timerMinutes: Int(reply[9])
        )
    }

    @discardableResult
    nonisolated private static func exchange(ip: String, port: UInt16, payload: [Int]) -> [UInt8]? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var timeout = timeval(tv_sec: 0, tv_usec: 500_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = port.bigEndian
        guard ip.withCString({ inet_aton($0, &target.sin_addr) }) != 0 else { return nil }
        let bytes = [UInt8(0x47), UInt8(0x54)] + payload.map { UInt8(max(0, min(255, $0))) }
        let sent = withUnsafePointer(to: &target) { targetPointer in
            targetPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bytes.withUnsafeBytes { buffer in
                    sendto(fd, buffer.baseAddress, bytes.count, 0, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == bytes.count else { return nil }
        var buffer = [UInt8](repeating: 0, count: 64)
        let received = buffer.withUnsafeMutableBytes { bytes in
            recv(fd, bytes.baseAddress, bytes.count, 0)
        }
        guard received >= 2 else { return nil }
        return Array(buffer.prefix(received)).dropFirst(2).map { $0 }
    }

    nonisolated private static func sendOnly(ip: String, port: UInt16, payload: [Int]) {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            NSLog("GyverTwink calibration: socket creation failed (%d)", errno)
            return
        }
        defer { close(fd) }
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = port.bigEndian
        guard ip.withCString({ inet_aton($0, &target.sin_addr) }) != 0 else {
            NSLog("GyverTwink calibration: invalid target IP %@", ip)
            return
        }
        let bytes = [UInt8(0x47), UInt8(0x54)] + payload.map { UInt8(max(0, min(255, $0))) }
        let sent = withUnsafePointer(to: &target) { targetPointer in
            targetPointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bytes.withUnsafeBytes { buffer in
                    sendto(fd, buffer.baseAddress, bytes.count, 0, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        if sent != bytes.count {
            NSLog("GyverTwink calibration: send failed to %@:%d (%d)", ip, port, errno)
        }
    }
}
