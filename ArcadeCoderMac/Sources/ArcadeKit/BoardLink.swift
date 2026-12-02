import Foundation
import CoreBluetooth

/// Native CoreBluetooth link to the Arcade Coder (stock firmware, paint module).
/// Notes learned the hard way (see repo README): writes must be WITH response,
/// frames must be Huffman-only DEFLATE, and the board must be idle when we start paint.
public final class BoardLink: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    public enum State: Equatable { case idle, bluetoothOff, unauthorized, scanning, connecting, preparing, ready }

    @Published public private(set) var state: State = .idle
    @Published public private(set) var detail = "Not connected"
    public var onPress: ((Int) -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var commandChar: CBCharacteristic?
    private var callbackChar: CBCharacteristic?
    private var wantConnected = false
    private var writeInFlight = false
    private var writeStartedAt = Date.distantPast
    private let writeTimeout = 3.0     // a write that never completes means the link is dead
    private let connectTimeout = 12.0  // CoreBluetooth connects never time out on their own
    private var lastSent: [UInt8]?
    private var lastSendTime = Date.distantPast
    private var sentFrames: [[UInt8]] = []
    private let minInterval = 0.2  // faster sustained writes drop the connection
    private let savedKey = "boardPeripheralID"

    public func connect() {
        wantConnected = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)  // triggers the permission prompt
        } else if central?.state == .poweredOn {
            begin()
        }
    }

    public func disconnect() {
        wantConnected = false
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        reset(.idle, "Not connected")
    }

    private func reset(_ s: State, _ d: String) {
        state = s; detail = d
        writeInFlight = false; lastSent = nil; sentFrames.removeAll()
        commandChar = nil; callbackChar = nil
    }

    // MARK: connection flow

    private func begin() {
        guard wantConnected, let c = central, c.state == .poweredOn,
              state != .scanning, state != .connecting, state != .preparing, state != .ready else { return }
        if let s = UserDefaults.standard.string(forKey: savedKey), let id = UUID(uuidString: s),
           let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            attach(p, "Connecting to saved board…")
            return
        }
        state = .scanning; detail = "Scanning for Arcade Coder…"
        c.scanForPeripherals(withServices: nil, options: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.state == .scanning else { return }
            self.detail = "Still looking… is the board on, and not connected to another app (ArcadeOS, the web Studio)?"
        }
    }

    private func attach(_ p: CBPeripheral, _ msg: String) {
        peripheral = p; p.delegate = self
        state = .connecting; detail = msg
        central?.connect(p, options: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + connectTimeout) { [weak self] in
            guard let self, self.state == .connecting, self.peripheral === p else { return }
            // the saved board may be off or out of range: forget it and scan afresh
            self.central?.cancelPeripheralConnection(p)
            UserDefaults.standard.removeObject(forKey: self.savedKey)
            self.reset(.idle, "Couldn't reach the board; scanning again…")
            self.begin()
        }
    }

    private func retryLater() {
        guard wantConnected else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.begin() }
    }

    public func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: begin()
        case .poweredOff: reset(.bluetoothOff, "Bluetooth is off")
        case .unauthorized: reset(.unauthorized, "Bluetooth permission denied — enable it in System Settings")
        default: reset(.idle, "Bluetooth unavailable")
        }
    }

    public func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                               advertisementData: [String: Any], rssi: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let l = name.lowercased()
        guard uuids.contains(CBUUID(string: Proto.serviceUUID)) || l.contains("gamer-tsw")
                || l.contains("arcade") || l.contains("coder") else { return }
        c.stopScan()
        UserDefaults.standard.set(p.identifier.uuidString, forKey: savedKey)
        attach(p, "Found \(name.isEmpty ? "board" : name), connecting…")
    }

    public func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        state = .preparing; detail = "Connected, setting up…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { p.discoverServices([CBUUID(string: Proto.serviceUUID)]) }
    }

    public func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        reset(.idle, "Connect failed: \(error?.localizedDescription ?? "unknown"); retrying…")
        UserDefaults.standard.removeObject(forKey: savedKey)
        retryLater()
    }

    public func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard wantConnected else { return }
        reset(.idle, "Disconnected; reconnecting…")
        retryLater()  // keep the saved board: the connect timeout handles a stale one
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = p.services?.first else { fail("Board service not found"); return }
        p.discoverCharacteristics([CBUUID(string: Proto.commandChar), CBUUID(string: Proto.callbackChar)], for: svc)
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            if ch.uuid == CBUUID(string: Proto.commandChar) { commandChar = ch }
            if ch.uuid == CBUUID(string: Proto.callbackChar) { callbackChar = ch }
        }
        guard let cb = callbackChar, commandChar != nil else { fail("Board characteristics missing"); return }
        p.setNotifyValue(true, for: cb)
    }

    public func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        guard error == nil, ch.isNotifying, let cmd = commandChar else { fail("Notify failed"); return }
        detail = "Starting paint module…"
        p.writeValue(Proto.startBuiltin("paint"), for: cmd, type: .withResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.state == .preparing else { return }
            self.state = .ready; self.detail = "Connected to Arcade Coder"
        }
    }

    private func fail(_ msg: String) {
        detail = msg
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
    }

    // MARK: frames out, presses in

    /// Send a frame if it changed and the link is free. Call as often as you like.
    public func send(_ deviceBytes: [UInt8]) {
        if state == .ready, writeInFlight, Date().timeIntervalSince(writeStartedAt) > writeTimeout {
            writeInFlight = false
            detail = "Board stopped responding; reconnecting…"
            if let p = peripheral { central?.cancelPeripheralConnection(p) }  // didDisconnect retries
            return
        }
        guard state == .ready, !writeInFlight, let p = peripheral, let cmd = commandChar,
              deviceBytes != lastSent, Date().timeIntervalSince(lastSendTime) >= minInterval else { return }
        writeInFlight = true; writeStartedAt = Date()
        lastSent = deviceBytes; lastSendTime = Date()
        sentFrames.append(deviceBytes); if sentFrames.count > 4 { sentFrames.removeFirst() }
        p.writeValue(Proto.paintFrame(deviceBytes), for: cmd, type: .withResponse)
    }

    public func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        writeInFlight = false
        if let error { lastSent = nil; detail = "Write error: \(error.localizedDescription)" }
    }

    public func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard state == .ready, ch.uuid == CBUUID(string: Proto.callbackChar), let data = ch.value else { return }
        for idx in Proto.decodePresses([UInt8](data), sentFrames: sentFrames) { onPress?(idx) }
        lastSent = nil  // repaint to wipe the firmware's brush pixel
    }
}
