import AudioToolbox
import Foundation

/// Main-thread observer of the default output's controls. No audio tap or polling.
final class VolumeObserver {
    private typealias Address = AudioObjectPropertyAddress
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private let route = Address(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                mScope: kAudioObjectPropertyScopeGlobal,
                                mElement: kAudioObjectPropertyElementMain)
    private let onChange: (Float, Bool) -> Void
    private var running = false
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var routeListener: Listener?
    private var controls = [Listener]()
    private var levels = [Address]()
    private var mutes = [Address]()
    private var previous: (Float, Bool)?

    init(onChange: @escaping (Float, Bool) -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard !running else { return }
        running = true
        routeListener = Listener(system, route) { [weak self] in self?.bindOutput() }
        bindOutput()
    }

    func stop() {
        running = false
        routeListener = nil
        controls.removeAll()
        device = AudioObjectID(kAudioObjectUnknown)
        previous = nil
    }

    private func bindOutput() {
        guard running else { return }
        controls.removeAll()
        previous = nil
        device = read(system, route) ?? AudioObjectID(kAudioObjectUnknown)
        guard device != kAudioObjectUnknown else { return }

        func addresses(_ selector: AudioObjectPropertySelector) -> [Address] {
            // Some outputs expose only separate left and right controls.
            let supported = [kAudioObjectPropertyElementMain, 1, 2].compactMap { channel -> Address? in
                var address = Address(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput,
                                      mElement: channel)
                return AudioObjectHasProperty(device, &address) ? address : nil
            }
            if let main = supported.first, main.mElement == kAudioObjectPropertyElementMain {
                return [main]
            }
            return supported
        }

        levels = addresses(kAudioDevicePropertyVolumeScalar)
        if levels.isEmpty { levels = addresses(kAudioHardwareServiceDeviceProperty_VirtualMainVolume) }
        mutes = addresses(kAudioDevicePropertyMute)
        let target = device
        controls = (levels + mutes).compactMap { address in
            Listener(target, address) { [weak self] in
                guard let self, self.running, self.device == target else { return }
                self.refresh()
            }
        }
        refresh() // Establish a baseline without reacting to launch or route changes.
    }

    private func refresh() {
        let values = levels.compactMap { read(device, $0).map(Float.init(bitPattern:)) }
        let flags = mutes.compactMap { read(device, $0) }
        guard values.count == levels.count, flags.count == mutes.count else { return }
        let volume = min(1, max(0, values.max() ?? 1))
        let muted = !flags.isEmpty && flags.allSatisfy { $0 != 0 }
        let old = previous
        previous = (volume, muted)
        guard let old, old != (volume, muted) else { return }
        onChange(volume, muted)
    }

    // Device IDs, mute flags, and Float32 level bit patterns all occupy four bytes.
    private func read(_ object: AudioObjectID, _ property: Address) -> UInt32? {
        var address = property
        var size = UInt32(MemoryLayout<UInt32>.size)
        var value: UInt32 = 0
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    /// Core Audio requires the identical block and queue when unregistering.
    private final class Listener {
        private let object: AudioObjectID
        private var address: Address
        private let block: AudioObjectPropertyListenerBlock

        init?(_ object: AudioObjectID, _ property: Address, handler: @escaping () -> Void) {
            self.object = object
            self.address = property
            block = { _, _ in handler() }
            guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr
                else { return nil }
        }

        deinit {
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
    }
}
