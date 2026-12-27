#if !targetEnvironment(macCatalyst)
import AVFoundation
import CarPlay
import Speech
import TonearmCore
import UIKit

/// Hands-free search for the iOS 27 CarPlay surface. Speech supplies live partial transcripts,
/// `VoiceEndpointing` decides when the driver has finished, and the phrase goes to the same search
/// the keyboard uses plus the connected libraries.
@MainActor
final class CarPlayVoiceSearchController: NSObject {
    private let interfaceController: CPInterfaceController
    private weak var search: CarPlaySearchController?
    /// On screen now. Cleared before dismissing it ourselves, so a driver closing it is recognisable.
    private var template: CPVoiceControlTemplate?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var watchdog: Task<Void, Never>?
    private var endpointing: VoiceEndpointing?
    private var recognizer = SFSpeechRecognizer(locale: .current)
    /// Rises with every attempt, so late callbacks from an earlier one are ignored.
    private var attempt = 0
    private var resumesMusic = false
    private var holdsMicrophone = false

    init(interfaceController: CPInterfaceController, search: CarPlaySearchController) {
        self.interfaceController = interfaceController
        self.search = search
        super.init()
    }

    func present() {
        guard CarPlaySearchAvailability.templateSupported, template == nil else { return }
        stopListening()
        attempt += 1
        let current = attempt
        let states = [
            Self.state("listening", String(localized: "Say a song, artist, or album"), "waveform", repeats: true),
            Self.state("searching", String(localized: "Searching your library…"), "magnifyingglass", repeats: true),
            Self.state("nothing", String(localized: "Didn’t catch that. Try again."), "ear"),
            Self.state("permission", String(localized: "Allow the microphone and speech recognition in iPhone Settings"), "mic.slash"),
            Self.state("language", String(localized: "Voice search isn’t available on this iPhone in your language"), "mic.slash"),
            Self.state("microphone", String(localized: "The microphone isn’t available. Try again."), "mic.slash")
        ]
        let voice = CPVoiceControlTemplate(voiceControlStates: states)
        template = voice
        interfaceController.delegate = self
        Task { @MainActor in
            do {
                // CarPlay shows this template modally only. Pushing it onto the stack is refused.
                _ = try await interfaceController.presentTemplate(voice, animated: true)
                await beginListening(attempt: current)
            } catch {
                if template === voice { template = nil }
                stopListening()
                search?.showVoiceProblem(String(localized: "Voice search couldn’t open. Try again."))
            }
        }
    }

    /// CarPlay disconnected: nothing may keep listening.
    func stop() {
        template = nil
        attempt += 1
        stopListening()
    }

    private static func state(_ identifier: String, _ title: String, _ symbol: String,
                              repeats: Bool = false) -> CPVoiceControlState {
        CPVoiceControlState(identifier: identifier, titleVariants: [title],
                            image: UIImage(systemName: symbol), repeats: repeats)
    }

    private func beginListening(attempt current: Int) async {
        let allowed = await requestAuthorization()
        guard current == attempt, template != nil else { return }
        guard allowed else { return close(showing: "permission") }
        // Privacy: never fall back to Apple's server recognition. The matching
        // Privacy Policy promise is that microphone audio stays on this iPhone.
        guard let recognizer else { return close(showing: "language") }
        guard recognizer.supportsOnDeviceRecognition else { return close(showing: "language") }
        guard recognizer.isAvailable else { return close(showing: "microphone") }
        do {
            resumesMusic = AudioPlayer.shared.isPlaying
            if resumesMusic { AudioPlayer.shared.pausePlayback() }
            holdsMicrophone = true
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers, .allowBluetoothHFP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // Never use Apple's server recognition: the audio and transcript
            // stay on this iPhone, matching the Privacy Policy.
            request.requiresOnDeviceRecognition = true
            Self.installTap(on: engine.inputNode, feeding: request)
            audioEngine = engine
            self.request = request
            endpointing = VoiceEndpointing(startedAt: Self.now)
            recognitionTask = Self.startRecognition(recognizer, request: request) { [weak self] text, ended in
                Task { @MainActor [weak self] in self?.heard(text, ended: ended, attempt: current) }
            }
            try engine.start()
            watchdog = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled, let self else { return }
                    self.checkForEnd(attempt: current)
                }
            }
        } catch {
            close(showing: "microphone")
        }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func heard(_ text: String, ended: Bool, attempt current: Int) {
        guard current == attempt else { return }
        endpointing?.heard(text, at: Self.now)
        checkForEnd(attempt: current, ended: ended)
    }

    private func checkForEnd(attempt current: Int, ended: Bool = false) {
        guard current == attempt, let endpointing else { return }
        switch endpointing.decision(at: Self.now, ended: ended) {
        case .keepListening: break
        case .nothingHeard: close(showing: "nothing")
        case .finish(let phrase):
            template?.activateVoiceControlState(withIdentifier: "searching")
            stopListening()
            Task { @MainActor in await self.showResults(for: phrase, attempt: current) }
        }
    }

    private func showResults(for phrase: String, attempt current: Int) async {
        guard let search else { return await dismiss() }
        let results = await search.voiceResults(for: phrase)
        // The driver closed the voice screen while the search ran.
        guard current == attempt, template != nil else { return }
        await dismiss()
        CarPlayRootBuilder.push(results, on: interfaceController)
    }

    /// Say what went wrong long enough to read, then return to the list.
    private func close(showing state: String) {
        stopListening()
        template?.activateVoiceControlState(withIdentifier: state)
        let current = attempt
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard current == attempt, template != nil else { return }
            await dismiss()
        }
    }

    private func dismiss() async {
        template = nil
        _ = try? await interfaceController.dismissTemplate(animated: true)
    }

    private func stopListening() {
        watchdog?.cancel()
        watchdog = nil
        endpointing = nil
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        request?.endAudio()
        request = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        audioEngine = nil
        guard holdsMicrophone else { return }
        holdsMicrophone = false
        // Give the speakers back: a session left on `.record` plays nothing.
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback, mode: .default)
        if resumesMusic {
            resumesMusic = false
            AudioPlayer.shared.resumePlayback()
        }
    }

    private func requestAuthorization() async -> Bool {
        guard await Self.speechAuthorized() else { return false }
        return await Self.recordPermissionGranted()
    }

    // TCC calls these completion handlers on its own queue. Written inside this @MainActor class
    // they inherited main-actor isolation, and Swift 6's runtime check trapped (TestFlight 513:
    // EXC_BREAKPOINT in requestAuthorization's closure). Non-isolated, with @Sendable handlers,
    // they only resume the continuation — safe from any queue.
    /// The tap runs on the real-time audio thread; it must not inherit this class's main-actor
    /// isolation (Swift 6 traps on that), so it's built here.
    private nonisolated static func installTap(on input: AVAudioInputNode,
                                               feeding request: SFSpeechAudioBufferRecognitionRequest) {
        let feed = RecognitionFeed(request)
        input.installTap(onBus: 0, bufferSize: 1_024, format: input.outputFormat(forBus: 0)) { @Sendable buffer, _ in
            feed.append(buffer)
        }
    }

    /// Speech calls the result handler on its own queue; every transcript hops to the main actor
    /// through `onUpdate`, with `ended` set when recognition stopped by itself.
    private nonisolated static func startRecognition(
        _ recognizer: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest,
        onUpdate: @escaping @Sendable (String, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { @Sendable result, error in
            onUpdate(result?.bestTranscription.formattedString ?? "", result?.isFinal == true || error != nil)
        }
    }

    private nonisolated static func speechAuthorized() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private nonisolated static func recordPermissionGranted() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVAudioApplication.requestRecordPermission { @Sendable allowed in
                continuation.resume(returning: allowed)
            }
        }
    }
}

extension CarPlayVoiceSearchController: CPInterfaceControllerDelegate {
    /// The driver closed the voice screen: turn the microphone off right away.
    nonisolated func templateDidDisappear(_ aTemplate: CPTemplate, animated: Bool) {
        let closed = ObjectIdentifier(aTemplate)
        Task { @MainActor in
            guard let template, ObjectIdentifier(template) == closed else { return }
            self.template = nil
            attempt += 1
            stopListening()
        }
    }
}

/// Carries the recognition request into the real-time tap. Speech documents
/// `SFSpeechAudioBufferRecognitionRequest.append(_:)` as callable from any thread, which is the
/// tap's whole use of it; the SDK just doesn't mark the class Sendable.
private final class RecognitionFeed: @unchecked Sendable {
    private let request: SFSpeechAudioBufferRecognitionRequest
    init(_ request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }
    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }
}
#endif
