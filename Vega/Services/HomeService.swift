import Foundation
import HomeKit
import Observation

/// Steuert Lampen, Steckdosen, Thermostate und Szenen aus Apple Home.
/// Schlösser, Tore und Alarmanlagen sind absichtlich nicht dabei.
@MainActor @Observable
final class HomeService: NSObject {
    private(set) var devices: [HomeDevice] = []
    private(set) var scenes: [String] = []
    private(set) var isOn: [UUID: Bool] = [:]
    private(set) var loaded = false
    private(set) var authorized = false

    @ObservationIgnored private var manager: HMHomeManager?
    @ObservationIgnored private var services: [UUID: HMService] = [:]
    @ObservationIgnored private var actionSets: [(name: String, home: HMHome, set: HMActionSet)] = []

    /// Fragt beim ersten Mal nach der Erlaubnis für Apple Home.
    func start() {
        guard manager == nil else { return }
        let m = HMHomeManager()
        m.delegate = self
        manager = m
    }

    private func waitUntilLoaded() async {
        start()
        for _ in 0..<30 where !loaded { try? await Task.sleep(for: .milliseconds(100)) }
    }

    fileprivate func reload() {
        guard let manager else { return }
        authorized = manager.authorizationStatus.contains(.authorized)
        loaded = true
        services = [:]
        actionSets = []
        var found: [HomeDevice] = []
        for home in manager.homes {
            for set in home.actionSets where !set.actions.isEmpty { actionSets.append((set.name, home, set)) }
            for accessory in home.accessories {
                for service in accessory.services {
                    let kind: HomeDevice.Kind
                    switch service.serviceType {
                    case HMServiceTypeLightbulb: kind = .light
                    case HMServiceTypeOutlet, HMServiceTypeSwitch: kind = .plug
                    case HMServiceTypeThermostat: kind = .thermostat
                    default: continue
                    }
                    services[service.uniqueIdentifier] = service
                    found.append(HomeDevice(id: service.uniqueIdentifier, name: service.name,
                                            room: accessory.room?.name ?? home.name, kind: kind))
                }
            }
        }
        devices = found.sorted { ($0.room, $0.name) < ($1.room, $1.name) }
        scenes = actionSets.map(\.name).sorted()
    }

    func refreshStates() async {
        for device in devices where device.kind != .thermostat {
            guard let c = characteristic(device.id, HMCharacteristicTypePowerState) else { continue }
            try? await c.readValue()
            if let on = c.value as? Bool { isOn[device.id] = on }
        }
    }

    private func characteristic(_ id: UUID, _ type: String) -> HMCharacteristic? {
        services[id]?.characteristics.first { $0.characteristicType == type }
    }

    /// Schaltet die gefundenen Geräte und gibt zurück, welche geklappt haben.
    func perform(_ action: HomeAction, target: String) async -> (done: [HomeDevice], failed: [HomeDevice]) {
        await waitUntilLoaded()
        return await perform(action, on: HomeMatcher.find(target, action: action, in: devices))
    }

    func perform(_ action: HomeAction, on targets: [HomeDevice]) async -> (done: [HomeDevice], failed: [HomeDevice]) {
        var done: [HomeDevice] = [], failed: [HomeDevice] = []
        for device in targets {
            do {
                switch action {
                case .on, .off:
                    try await write(action == .on, device, HMCharacteristicTypePowerState)
                    isOn[device.id] = action == .on
                case .brightness(let percent):
                    if percent == 0 {
                        try await write(false, device, HMCharacteristicTypePowerState)
                    } else {
                        try await write(percent, device, HMCharacteristicTypeBrightness)
                        try await write(true, device, HMCharacteristicTypePowerState)
                    }
                    isOn[device.id] = percent > 0
                case .temperature(let degrees):
                    let c = characteristic(device.id, HMCharacteristicTypeTargetTemperature)
                    let low = c?.metadata?.minimumValue?.doubleValue ?? 10
                    let high = c?.metadata?.maximumValue?.doubleValue ?? 30
                    try await write(min(max(degrees, low), high), device, HMCharacteristicTypeTargetTemperature)
                }
                done.append(device)
            } catch { failed.append(device) }
        }
        return (done, failed)
    }

    private func write(_ value: Any, _ device: HomeDevice, _ type: String) async throws {
        guard let c = characteristic(device.id, type) else { throw SpokenError("Das kann \(device.name) nicht.") }
        try await c.writeValue(value)
    }

    /// Gibt den Namen der gestarteten Szene zurück, nil wenn es sie nicht gibt.
    func runScene(_ name: String) async throws -> String? {
        await waitUntilLoaded()
        guard let match = actionSets.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        try await match.home.executeActionSet(match.set)
        return match.name
    }
}

extension HomeService: HMHomeManagerDelegate {
    nonisolated func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        Task { @MainActor in self.reload() }
    }
    nonisolated func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        Task { @MainActor in self.reload() }
    }
}
