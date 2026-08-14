import CoreAudio
import Foundation

/// Looks up CoreAudio device IDs by name (e.g. "BlackHole 2ch") so the
/// receiver can route its output there instead of the system default.
enum CoreAudioDeviceFinder {
    enum FinderError: Error, LocalizedError {
        case deviceNotFound(String)

        var errorDescription: String? {
            switch self {
            case .deviceNotFound(let name):
                return "Couldn't find an audio device named \"\(name)\". Is BlackHole installed and has the Mac been rebooted since install?"
            }
        }
    }

    static func findDevice(named targetName: String) throws -> AudioDeviceID {
        var propertySize: UInt32 = 0
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &propertySize)
        guard status == noErr else { throw FinderError.deviceNotFound(targetName) }

        let deviceCount = Int(propertySize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: deviceCount)

        status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &propertySize, &deviceIDs)
        guard status == noErr else { throw FinderError.deviceNotFound(targetName) }

        for deviceID in deviceIDs {
            if let name = deviceName(for: deviceID), name == targetName {
                return deviceID
            }
        }

        throw FinderError.deviceNotFound(targetName)
    }

    private static func deviceName(for deviceID: AudioDeviceID) -> String? {
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = withUnsafeMutablePointer(to: &name) { namePtr -> OSStatus in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, namePtr)
        }

        guard status == noErr else { return nil }
        return name as String
    }
}
