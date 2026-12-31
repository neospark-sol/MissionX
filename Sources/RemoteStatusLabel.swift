import SwiftUI

/// Shows availability, not an assertion that a client is currently connected.
struct RemoteStatusLabel: View {
    @ObservedObject private var remote = RemoteAvailability.shared

    @ObservedObject private var away = AwayMode.shared

    // Read in the body so the help text follows a change in the AI Model menu.
    @AppStorage(ModelProvider.providerKey) private var provider = ""
    // With no model chosen, the text also follows a model server starting or stopping.
    @AppStorage(ModelProvider.seenKey) private var seen = 0.0

    var body: some View {
        let _ = (provider, seen)
        Label(remote.listening ? (away.enabled ? "Away on" : "Remote on") : "On this Mac",
              systemImage: remote.listening ? "network" : "lock.fill")
            .help(remote.listening
                ? "Connected apps can request window titles and actions. Pause Remote Control in the MissionX menu."
                : "Remote Control is off. \(ModelProvider.transcriptNote) Local search stays on this Mac.")
    }
}
