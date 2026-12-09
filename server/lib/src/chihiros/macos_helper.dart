/// The macOS Bluetooth helper: a small Swift program on CoreBluetooth that
/// the server compiles on first use (see `helper.dart`).
///
/// It reads one JSON request per line on stdin and writes one JSON message
/// per line on stdout:
///
/// - requests: `{"id": 1, "op": "scan", "seconds": 10}`, `stopScan`,
///   `connect` / `disconnect` `{"device": <identifier>}`,
///   `write` `{"device": …, "data": [bytes]}`
/// - replies: `{"reply": 1, "ok": true}` or
///   `{"reply": 1, "ok": false, "error": <code>, "message": …}`, where the
///   code is `off`, `unauthorized`, `unsupported`, `notFound`,
///   `notChihiros`, `notConnected` or `failed`
/// - events: `{"event": "state", "state": "on"}`,
///   `{"event": "found", "device": …, "name": …, "rssi": -60}`,
///   `{"event": "disconnected", "device": …}`
library;

/// Bump when [macosHelperSource] changes, so it is compiled again.
const macosHelperVersion = 1;

const macosHelperSource = r'''
// Aquarium Checker Bluetooth helper for macOS. Built and started by the
// Aquarium Checker server; see server/lib/src/chihiros/macos_helper.dart.
import CoreBluetooth
import Foundation

let uartService = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
let uartRx = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
let uartTx = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")

func emit(_ message: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: message) else {
        return
    }
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data([0x0A]))
}

func reply(_ id: Int) {
    emit(["reply": id, "ok": true])
}

func fail(_ id: Int, _ code: String, _ text: String) {
    emit(["reply": id, "ok": false, "error": code, "message": text])
}

final class Helper: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var known: [UUID: CBPeripheral] = [:]
    private var rx: [UUID: CBCharacteristic] = [:]
    private var connecting: [UUID: Int] = [:]
    private var writes: [UUID: [Int]] = [:]
    private var scanRequest: Int?
    private var scanTimer: Timer?
    private var waiting: [(Int, () -> Void)] = []

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: Requests

    func handle(_ line: String) {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let request = object as? [String: Any],
              let op = request["op"] as? String else {
            return
        }
        let id = request["id"] as? Int ?? 0
        let device = request["device"] as? String
        whenPoweredOn(id) {
            switch op {
            case "scan":
                self.scan(id, seconds: request["seconds"] as? Double ?? 10)
            case "stopScan":
                self.finishScan()
                reply(id)
            case "connect":
                self.connect(id, device)
            case "write":
                self.write(id, device, request["data"] as? [Int] ?? [])
            case "disconnect":
                self.disconnect(id, device)
            default:
                fail(id, "failed", "Unknown request \(op)")
            }
        }
    }

    private func whenPoweredOn(_ id: Int, _ action: @escaping () -> Void) {
        switch central.state {
        case .poweredOn:
            action()
        case .unknown, .resetting:
            waiting.append((id, action))
        default:
            failForState(id)
        }
    }

    private func failForState(_ id: Int) {
        switch central.state {
        case .poweredOff:
            fail(id, "off", "Bluetooth is off.")
        case .unauthorized:
            fail(id, "unauthorized", "Bluetooth is not allowed.")
        case .unsupported:
            fail(id, "unsupported", "Bluetooth LE is not supported.")
        default:
            fail(id, "failed", "Bluetooth is not ready.")
        }
    }

    private func stateName(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "on"
        case .poweredOff: return "off"
        case .unauthorized: return "unauthorized"
        case .unsupported: return "unsupported"
        default: return "unknown"
        }
    }

    private func scan(_ id: Int, seconds: Double) {
        finishScan()
        scanRequest = id
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanTimer = Timer.scheduledTimer(
            withTimeInterval: max(1, seconds), repeats: false
        ) { [weak self] _ in
            self?.finishScan()
        }
    }

    private func finishScan() {
        scanTimer?.invalidate()
        scanTimer = nil
        if central.isScanning {
            central.stopScan()
        }
        if let id = scanRequest {
            scanRequest = nil
            reply(id)
        }
    }

    private func peripheral(for device: String?) -> CBPeripheral? {
        guard let device = device, let uuid = UUID(uuidString: device) else {
            return nil
        }
        if let peripheral = known[uuid] {
            return peripheral
        }
        // Known to macOS from an earlier scan, also in an earlier run.
        if let peripheral = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            known[uuid] = peripheral
            return peripheral
        }
        return nil
    }

    private func connect(_ id: Int, _ device: String?) {
        guard let peripheral = peripheral(for: device) else {
            fail(id, "notFound", "Device not found.")
            return
        }
        let uuid = peripheral.identifier
        if peripheral.state == .connected && rx[uuid] != nil {
            reply(id)
            return
        }
        if let earlier = connecting[uuid] {
            fail(earlier, "failed", "Replaced by a newer request.")
        }
        connecting[uuid] = id
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    private func write(_ id: Int, _ device: String?, _ bytes: [Int]) {
        guard let peripheral = peripheral(for: device),
              peripheral.state == .connected,
              let characteristic = rx[peripheral.identifier] else {
            fail(id, "notConnected", "Not connected.")
            return
        }
        let data = Data(bytes.map { UInt8(truncatingIfNeeded: $0) })
        if characteristic.properties.contains(.write) {
            writes[peripheral.identifier, default: []].append(id)
            peripheral.writeValue(data, for: characteristic, type: .withResponse)
        } else {
            peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
            reply(id)
        }
    }

    private func disconnect(_ id: Int, _ device: String?) {
        if let peripheral = peripheral(for: device) {
            if let pending = connecting.removeValue(forKey: peripheral.identifier) {
                fail(pending, "failed", "Cancelled.")
            }
            central.cancelPeripheralConnection(peripheral)
        }
        reply(id)
    }

    private func connectFailed(_ peripheral: CBPeripheral, _ code: String, _ text: String) {
        if let id = connecting.removeValue(forKey: peripheral.identifier) {
            fail(id, code, text)
        }
        central.cancelPeripheralConnection(peripheral)
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        emit(["event": "state", "state": stateName(central.state)])
        if central.state == .unknown || central.state == .resetting {
            return
        }
        let pending = waiting
        waiting = []
        for (id, action) in pending {
            if central.state == .poweredOn {
                action()
            } else {
                failForState(id)
            }
        }
        if central.state != .poweredOn {
            // Bluetooth went off: every connection and scan has ended.
            finishScan()
            for (_, id) in connecting {
                failForState(id)
            }
            connecting = [:]
            for (uuid, ids) in writes {
                for id in ids {
                    fail(id, "failed", "Disconnected.")
                }
                writes[uuid] = nil
            }
            for uuid in Array(rx.keys) {
                rx[uuid] = nil
                emit(["event": "disconnected", "device": uuid.uuidString])
            }
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        known[peripheral.identifier] = peripheral
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            ?? peripheral.name ?? ""
        var message: [String: Any] = [
            "event": "found", "device": peripheral.identifier.uuidString, "name": name,
        ]
        if RSSI.intValue != 127 {
            message["rssi"] = RSSI.intValue
        }
        emit(message)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([uartService])
    }

    func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
    ) {
        if let id = connecting.removeValue(forKey: peripheral.identifier) {
            fail(id, "failed", error?.localizedDescription ?? "Could not connect.")
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        let uuid = peripheral.identifier
        rx[uuid] = nil
        if let id = connecting.removeValue(forKey: uuid) {
            fail(id, "failed", error?.localizedDescription ?? "Disconnected.")
        }
        for id in writes.removeValue(forKey: uuid) ?? [] {
            fail(id, "failed", "Disconnected.")
        }
        emit(["event": "disconnected", "device": uuid.uuidString])
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == uartService }) else {
            connectFailed(peripheral, "notChihiros",
                          error?.localizedDescription ?? "No Chihiros service.")
            return
        }
        peripheral.discoverCharacteristics([uartRx, uartTx], for: service)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        let characteristics = service.characteristics ?? []
        guard let rxCharacteristic = characteristics.first(where: { $0.uuid == uartRx }) else {
            connectFailed(peripheral, "notChihiros",
                          error?.localizedDescription ?? "No Chihiros service.")
            return
        }
        rx[peripheral.identifier] = rxCharacteristic
        // Some devices only accept commands once answers are subscribed to.
        if let tx = characteristics.first(where: { $0.uuid == uartTx }),
           tx.properties.contains(.notify) || tx.properties.contains(.indicate) {
            peripheral.setNotifyValue(true, for: tx)
        }
        if let id = connecting.removeValue(forKey: peripheral.identifier) {
            reply(id)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard var queue = writes[peripheral.identifier], !queue.isEmpty else {
            return
        }
        let id = queue.removeFirst()
        writes[peripheral.identifier] = queue
        if let error = error {
            fail(id, "failed", error.localizedDescription)
        } else {
            reply(id)
        }
    }
}

let helper = Helper()
DispatchQueue.global(qos: .userInitiated).async {
    while let line = readLine() {
        DispatchQueue.main.async {
            helper.handle(line)
        }
    }
    // The server has gone: stop too.
    DispatchQueue.main.async {
        exit(0)
    }
}
RunLoop.main.run()
''';

/// Embedded in the helper, so macOS can ask for Bluetooth access.
const macosHelperInfoPlist = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>io.github.aquarium-checker.bluetooth</string>
  <key>CFBundleName</key>
  <string>Aquarium Checker Bluetooth</string>
  <key>NSBluetoothAlwaysUsageDescription</key>
  <string>Aquarium Checker connects to your Chihiros lights, dosing pumps and CO2 controllers over Bluetooth.</string>
</dict>
</plist>
''';
