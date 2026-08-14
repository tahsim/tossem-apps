import AVFAudio
import AudioToolbox
import Foundation
import Network
import os.log

/// Advertises a Bonjour service, accepts a single connection from the
/// MicBridge iPhone app, decodes the incoming PCM frames, and plays them
/// into the BlackHole 2ch virtual device so system apps can pick it up
/// as a microphone input.
@MainActor
final class AudioReceiver: ObservableObject {
    enum State: Equatable {
        case idle
        case waitingForPhone
        case receiving
        case error(String)
    }

    @Published private(set) var state: State = .idle

    private static let logger = Logger(subsystem: "com.tossemapps.micbridge.mac", category: "AudioReceiver")
    private static let outputDeviceName = "BlackHole 2ch"

    private var listener: NWListener?
    private var connection: NWConnection?
    private let reassembler = FrameReassembler()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var playbackFormat: AVAudioFormat!

    func start() {
        guard listener == nil else { return }

        do {
            try configureEngineOutput()
        } catch {
            state = .error((error as? LocalizedError)?.errorDescription ?? "\(error)")
            Self.logger.error("Failed to configure BlackHole output: \(String(describing: error))")
            return
        }

        do {
            let params = NWParameters.tcp
            params.includePeerToPeer = true
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: MicBridgeProtocol.tcpPort)!)
            listener.service = NWListener.Service(type: MicBridgeProtocol.serviceType)

            listener.newConnectionHandler = { [weak self] newConnection in
                Task { @MainActor in
                    self?.accept(newConnection)
                }
            }
            listener.stateUpdateHandler = { [weak self] newState in
                Task { @MainActor in
                    self?.handleListenerState(newState)
                }
            }

            listener.start(queue: .main)
            self.listener = listener
            state = .waitingForPhone
        } catch {
            state = .error("Couldn't start listening: \(error.localizedDescription)")
            Self.logger.error("Listener start failed: \(String(describing: error))")
        }
    }

    func stop() {
        connection?.cancel()
        connection = nil
        listener?.cancel()
        listener = nil
        player.stop()
        engine.stop()
        state = .idle
    }

    // MARK: - Engine / BlackHole routing

    private func configureEngineOutput() throws {
        let deviceID = try CoreAudioDeviceFinder.findDevice(named: Self.outputDeviceName)

        engine.attach(player)

        playbackFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: MicBridgeProtocol.sampleRate,
            channels: 2,
            interleaved: false
        )

        engine.connect(player, to: engine.mainMixerNode, format: playbackFormat)

        // Route the engine's output hardware unit to BlackHole instead of
        // the system default output device.
        guard let audioUnit = engine.outputNode.audioUnit else {
            throw NSError(domain: "MicBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: "No output audio unit available"])
        }

        var mutableDeviceID = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &mutableDeviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard status == noErr else {
            throw NSError(domain: "MicBridge", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Failed to route output to BlackHole (status \(status))"])
        }

        try engine.start()
        player.play()
    }

    // MARK: - Networking

    private func handleListenerState(_ newState: NWListener.State) {
        switch newState {
        case .failed(let error):
            state = .error("Listener failed: \(error.localizedDescription)")
            listener = nil
        default:
            break
        }
    }

    private func accept(_ newConnection: NWConnection) {
        // Only support one phone connected at a time for v1.
        connection?.cancel()
        connection = newConnection

        newConnection.stateUpdateHandler = { [weak self] connState in
            Task { @MainActor in
                self?.handleConnectionState(connState)
            }
        }
        newConnection.start(queue: .main)
        receiveNext(on: newConnection)
    }

    private func handleConnectionState(_ connState: NWConnection.State) {
        switch connState {
        case .ready:
            state = .receiving
        case .failed, .cancelled:
            if connection != nil {
                state = .waitingForPhone
            }
            connection = nil
        default:
            break
        }
    }

    private func receiveNext(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            Task { @MainActor in
                if let data, !data.isEmpty {
                    self.handleIncoming(data)
                }
                if isComplete || error != nil {
                    connection.cancel()
                    return
                }
                self.receiveNext(on: connection)
            }
        }
    }

    private func handleIncoming(_ data: Data) {
        let frames = reassembler.feed(data)
        for frame in frames {
            schedule(pcmFrame: frame)
        }
    }

    private func schedule(pcmFrame: Data) {
        let sampleCount = pcmFrame.count / MemoryLayout<Int16>.size
        guard sampleCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: playbackFormat, frameCapacity: AVAudioFrameCount(sampleCount)) else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(sampleCount)

        pcmFrame.withUnsafeBytes { (rawBuffer: UnsafeRawBufferPointer) in
            let int16Pointer = rawBuffer.bindMemory(to: Int16.self)
            guard let leftChannel = buffer.floatChannelData?[0],
                  let rightChannel = buffer.floatChannelData?[1] else { return }
            for i in 0..<sampleCount {
                let sample = Float(int16Pointer[i]) / Float(Int16.max)
                leftChannel[i] = sample
                rightChannel[i] = sample
            }
        }

        player.scheduleBuffer(buffer, completionHandler: nil)
    }
}
