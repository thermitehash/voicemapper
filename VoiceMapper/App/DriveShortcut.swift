import AppIntents

/// "Hey Siri, start drive practice in VoiceMapper". Starts the audio without
/// opening the app, so it works hands-free with the phone locked.
struct StartDrivePracticeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Start Drive Practice"
    static let description = IntentDescription("Plays a short, spoken practice session. The microphone stays off.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let player = DrivePlayer.shared else { throw DrivePracticeUnavailable(message: "VoiceMapper isn't ready yet. Please try again.") }
        if let message = await player.start().message { throw DrivePracticeUnavailable(message: message) }
        if let error = player.lastError { throw DrivePracticeUnavailable(message: error) }
        return .result()
    }
}

struct DrivePracticeUnavailable: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

struct VoiceMapperShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartDrivePracticeIntent(),
            phrases: [
                "Start drive practice in \(.applicationName)",
                "Start \(.applicationName) drive practice",
                "Drive practice with \(.applicationName)",
            ],
            shortTitle: "Drive Practice",
            systemImageName: "car")
    }
}
