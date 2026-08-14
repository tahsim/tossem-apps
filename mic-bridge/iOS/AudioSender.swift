import AVFAudio
import Foundation
import Network
import os.log

/// Discovers the MicBridge Mac app on the local network via Bonjour,
/// taps the iPhone's microphone, converts to mono 16-bit PCM, and
/// streams it over a single TCP connection.
@MainActor
final class AudioSender: ObservableObject {
    enum State: Equatable {
        case idle
        case searchingForMac
        case connected
        case error(String)
    }

    @Published private(set) var state: State = .idle

    private static let logger = Logger(subsystem: "com.tossemapps.micbridge.ios", category: "AudioSender")

    private var browser: NWBrowser?
    private var connection: NWConnection?
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var targetFormat: AVAudioFormat!

    func start() {
        guard connection == nil, browser == nil else { return }

        do {
            try activateAudioSession()
        } catch {
            state = .error("Mic session failed: \(error.localizedDescription)")
            return
        }

        state = .searchingForMac
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: MicBridgeProtocol.serviceType, domain: MicBridgeProtocol.serviceDomain), using: params)

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, let first = results.first else { return }
            Task { @MainActor in
                self.connect(to: first.endpoint)
            }
        }
        browser.stateUpdateHandler = { [weak self] newState in
            if case .failed(let error) = newState {
                Task { @MainActor in
                    self?.state = .error("Search failed: \(error.localizedDescription)")
                }
            }
        }

        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
        connection?.cancel()
        connection = nil
        stopTap()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        state = .idle
    }

    // MARK: - Networking

    private func connect(to endpoint: NWEndpoint) {
        browser?.cancel()
        browser = nil

        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.stateUpdateHandler = { [weak self] connState in
            Task { @MainActor in
                self?.handleConnectionState(connState)
            }
        }
        connection.start(queue: .main)
        self.connection = connection
    }

    private func handleConnectionState(_ connState: NWConnection.State) {
        switch connState {
        case .ready:
            state = .connected
            startTap()
        case .failed(let error):
            state = .error("Connection lost: \(error.localizedDescription)")
            connection = nil
            stopTap()
            // Retry discovery so a dropped Wi-Fi hiccup self-heals.
            start()
        case .cancelled:
            stopTap()
        default:
            break
        }
    }

    // MARK: - Microphone capture

    private func activateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setPreferredSampleRate(MicBridgeProtocol.sampleRate)
        try session.setActive(true)
    }

    private func startTap() {
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: MicBridgeProtocol.sampleRate,
            channels: 1,
            interleaved: true
        )
        converter = AVAudioConverter(from: inputFormat, to: targetFormat)

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.handleMicBuffer(buffer)
        }

        do {
            try engine.start()
        } catch {
            state = .error("Mic engine failed: \(error.localizedDescription)")
        }
    }

    private func stopTap() {
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning {
            engine.stop()
        }
    }

    nonisolated private func handleMicBuffer(_ buffer: AVAudioPCMBuffer) {
        Task { @MainActor in
            guard let converter, let targetFormat, let connection, state == .connected else { return }

            let ratio = targetFormat.sampleRate / buffer.format.sampleRate
            let outputCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outputCapacity) else { return }

            var error: NSError?
            let status = converter.convert(to: outputBuffer, error: &error) { _, inputStatus in
                inputStatus.pointee = .haveData
                return buffer
            }

            guard status != .error, error == nil, outputBuffer.frameLength > 0 else { return }

            let sampleCount = Int(outputBuffer.frameLength)
            guard let int16Data = outputBuffer.int16ChannelData?[0] else { return }
            let payload = Data(bytes: int16Data, count: sampleCount * MemoryLayout<Int16>.size)
            let packet = FrameCodec.encode(payload)

            connection.send(content: packet, completion: .contentProcessed { sendError in
                if let sendError {
                    Self.logger.error("Send failed: \(String(describing: sendError))")
                }
            })
        }
    }
}
