import SwiftUI

struct ContentView: View {
    @StateObject private var sender = AudioSender()
    @State private var isOn = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: symbolName)
                .font(.system(size: 64))
                .foregroundStyle(iconColor)
                .symbolEffect(.pulse, isActive: sender.state == .connected)

            Text(statusText)
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Toggle("Send mic to Mac", isOn: $isOn)
                .toggleStyle(.switch)
                .font(.title3)
                .padding(.horizontal, 40)
                .onChange(of: isOn) { _, newValue in
                    if newValue {
                        sender.start()
                    } else {
                        sender.stop()
                    }
                }

            Spacer()

            Text("Keep this app open and your iPhone unlocked while sending. Both devices need to be on the same Wi-Fi network.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer()
        }
        .padding()
    }

    private var symbolName: String {
        switch sender.state {
        case .idle: return "mic.slash"
        case .searchingForMac: return "wifi"
        case .connected: return "mic.fill"
        case .error: return "exclamationmark.triangle"
        }
    }

    private var iconColor: Color {
        switch sender.state {
        case .idle: return .secondary
        case .searchingForMac: return .orange
        case .connected: return .green
        case .error: return .red
        }
    }

    private var statusText: String {
        switch sender.state {
        case .idle: return "Off"
        case .searchingForMac: return "Looking for your Mac…"
        case .connected: return "Streaming to Mac"
        case .error(let message): return message
        }
    }
}

#Preview {
    ContentView()
}
