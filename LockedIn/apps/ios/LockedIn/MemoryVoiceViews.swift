import AVFAudio
import Combine
import LockedInKit
import SwiftUI

/// Retains only a photo position or pin ID through the system permission
/// alert. Private media and any actual editor state still lose their scope.
@MainActor @Observable final class MemoryVoicePermission {
    enum Target: Equatable {
        case point(MemoryPoint)
        case pin(UUID)
    }

    struct Continuation: Identifiable {
        let id = UUID()
        let target: Target
    }

    private(set) var status = AVAudioApplication.shared.recordPermission
    private(set) var ready: Continuation?
    @ObservationIgnored private var token: UUID?

    func updateStatus() {
        if token == nil { status = AVAudioApplication.shared.recordPermission }
    }

    func request(for target: Target) {
        guard token == nil, ready == nil else { return }
        let continuation = Continuation(target: target)
        token = continuation.id
        Task { [weak self] in
            _ = await AVAudioApplication.requestRecordPermission()
            guard let self, token == continuation.id else { return }
            token = nil
            updateStatus()
            ready = continuation
        }
    }

    func discardContinuation() {
        token = nil
        ready = nil
        updateStatus()
    }
}

@MainActor @Observable final class MemoryVoicePlayback {
    private(set) var currentID: UUID?
    private(set) var loading = false
    private(set) var issueID: UUID?
    private(set) var issue: String?
    @ObservationIgnored private var request = UUID()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var ownsAudioSession = false

    func toggle(_ id: UUID, load: @escaping @MainActor () async throws -> MemoryVoiceClip) {
        let alreadySelected = currentID == id
        stop()
        guard !alreadySelected else { return }
        currentID = id
        loading = true
        let attempt = request
        work = Task { [weak self] in
            do {
                let clip = try await load()
                guard !Task.isCancelled, self?.request == attempt else { return }
                let duration = try self?.start(clip) ?? 0
                try await Task.sleep(for: .seconds(duration))
                if self?.request == attempt { self?.stop() }
            } catch {
                guard !Task.isCancelled, self?.request == attempt else { return }
                self?.stop()
                self?.issueID = id
                self?.issue = error is LockedInError ? error.memoryEditCopy : "Couldn’t play this voice note."
            }
        }
    }

    func stop() {
        request = UUID()
        work?.cancel()
        work = nil
        player?.stop()
        player = nil
        if ownsAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudioSession = false
        }
        currentID = nil
        loading = false
        issueID = nil
        issue = nil
    }

    private func start(_ clip: MemoryVoiceClip) throws -> TimeInterval {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .spokenAudio)
        try audio.setActive(true)
        ownsAudioSession = true
        let next = try AVAudioPlayer(data: clip.wav)
        guard next.play() else { throw LockedInError.invalidMemoryVoice }
        player = next
        loading = false
        return next.duration + 0.1
    }
}

struct MemoryVoicePlayButton: View {
    let id: UUID
    let label: String
    let playback: MemoryVoicePlayback
    let load: @MainActor () async throws -> MemoryVoiceClip

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                playback.toggle(id, load: load)
            } label: {
                if playback.currentID == id {
                    Label(playback.loading ? "Cancel loading" : "Stop playback", systemImage: "stop.fill")
                        .memoryActionLabel()
                } else {
                    Label(label, systemImage: "play.fill").memoryActionLabel()
                }
            }
            if playback.issueID == id, let issue = playback.issue { Text(issue).memoryIssue() }
        }
    }
}

struct MemoryVoiceDraftView: View {
    @Binding var clip: MemoryVoiceClip?
    @Binding var isRecording: Bool
    let isSample: Bool
    let disabled: Bool
    let permission: MemoryVoicePermission
    let requestPermission: () -> Void

    @Environment(\.scenePhase) private var phase
    @State private var capture = MemoryVoiceCapture()
    @State private var preview = MemoryVoicePlayback()
    @State private var previewID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(instructions)
                .font(.footnote).foregroundStyle(LockedInTheme.muted)
            if let start = capture.startedAt {
                TimelineView(.periodic(from: start, by: 0.25)) { context in
                    let seconds = max(0, min(10, Int(context.date.timeIntervalSince(start))))
                    Label("Recording · \(seconds) / 10s", systemImage: "waveform")
                        .font(.headline).foregroundStyle(LockedInTheme.accent)
                        .accessibilityLabel("Recording, \(seconds) of 10 seconds")
                }
                Button("Stop recording") { capture.finish() }.frame(minHeight: 44)
            } else if isSample || permission.status == .granted {
                Button {
                    if isSample {
                        preview.stop()
                        clip = .sample
                    } else {
                        preview.stop()
                        capture.record()
                        isRecording = capture.busy
                    }
                } label: {
                    Label(recordLabel, systemImage: "mic").memoryActionLabel()
                }
                .disabled(disabled || capture.busy || phase != .active)
            } else if permission.status == .undetermined {
                Button("Enable microphone", action: requestPermission)
                    .frame(minHeight: 44)
                    .disabled(disabled || phase != .active)
            }
            if let clip, !capture.busy {
                MemoryVoicePlayButton(id: previewID, label: "Preview voice note", playback: preview) { clip }
                    .disabled(disabled)
                Button("Discard recording", role: .destructive) {
                    preview.stop()
                    self.clip = nil
                }
                .frame(minHeight: 44)
                .disabled(disabled)
            }
            if let issue = capture.issue { Text(issue).memoryIssue() }
        }
        .onChange(of: capture.busy) { _, busy in isRecording = busy }
        .onChange(of: capture.result) { _, result in
            if phase == .active, let result {
                clip = result.clip
                capture.clearResult()
            }
        }
        .onChange(of: disabled) { _, blocked in if blocked { preview.stop() } }
        .onChange(of: phase) { _, next in if next != .active { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if audioInterruptionBegan(event) { stop() }
        }
        .onReceive(memoryAudioRoutes) { event in
            if audioOutputWasDisconnected(event) { stop() }
        }
        .onDisappear { stop() }
    }

    private var recordLabel: String {
        if isSample { return clip == nil ? "Add sample recording" : "Replace sample recording" }
        return clip == nil ? "Record" : "Record again"
    }

    private var instructions: String {
        if isSample { return "Try a sample sound. Your microphone won’t be used." }
        switch permission.status {
        case .granted: return "Record up to 10 seconds. You can listen before you share."
        case .undetermined: return "Allow microphone access first. Then tap Record when you’re ready. Written notes don’t need access."
        case .denied: return "Microphone access is off. Turn it on in Settings, or write a note instead."
        @unknown default: return "The microphone isn’t available right now. You can still write a note."
        }
    }

    private func stop() {
        preview.stop()
        capture.cancel()
        capture.clearResult()
        isRecording = false
    }
}

private struct CapturedMemoryVoice: Equatable {
    let id = UUID()
    let clip: MemoryVoiceClip
}

@MainActor @Observable private final class MemoryVoiceCapture {
    private(set) var startedAt: Date?
    private(set) var busy = false
    private(set) var result: CapturedMemoryVoice?
    private(set) var issue: String?
    @ObservationIgnored private var recording: AVAudioRecorder?
    @ObservationIgnored private var scratch: URL?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var attempt = UUID()
    @ObservationIgnored private var ownsAudioSession = false

    func record() {
        guard !busy else { return }
        issue = nil
        result = nil
        guard AVAudioApplication.shared.recordPermission == .granted else {
            issue = "Microphone access is off. Turn it on in Settings, or write a note instead."
            return
        }
        busy = true
        attempt = UUID()
        let token = attempt
        do { try startRecorder() }
        catch {
            cancel()
            issue = "Couldn’t record. Try again, or write a note instead."
            return
        }
        job = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(10)) }
            catch { return }
            if self?.attempt == token { self?.finish() }
        }
    }

    func clearResult() { result = nil }

    private func startRecorder() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lockedin-voice-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        scratch = directory
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .default, options: .defaultToSpeaker)
        try audio.setActive(true)
        ownsAudioSession = true
        let recorder = try AVAudioRecorder(url: directory.appendingPathComponent("draft.caf"), settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: MemoryVoiceClip.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ])
        recording = recorder
        guard recorder.record(forDuration: 10) else { throw LockedInError.invalidMemoryVoice }
        startedAt = .now
    }

    func finish() {
        guard let recording else { return }
        recording.stop()
        defer { cancel() }
        do {
            let file = try AVAudioFile(forReading: recording.url, commonFormat: .pcmFormatInt16, interleaved: false)
            let frames = AVAudioFrameCount(min(file.length, AVAudioFramePosition(MemoryVoiceClip.maxFrames)))
            guard frames >= MemoryVoiceClip.minFrames, file.processingFormat.sampleRate == Double(MemoryVoiceClip.sampleRate),
                  file.processingFormat.channelCount == 1,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else {
                throw LockedInError.invalidMemoryVoice
            }
            try file.read(into: buffer, frameCount: frames)
            guard let channel = buffer.int16ChannelData?.pointee else { throw LockedInError.invalidMemoryVoice }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            result = try .init(clip: MemoryVoiceClip(samples: samples))
        } catch {
            issue = "Couldn’t keep that recording. Try again and record for at least a moment."
        }
    }

    func cancel() {
        attempt = UUID()
        job?.cancel()
        job = nil
        recording?.stop()
        recording = nil
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
        if ownsAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudioSession = false
        }
        startedAt = nil
        busy = false
    }
}

func audioInterruptionBegan(_ event: Notification) -> Bool {
    (event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
}

var memoryAudioRoutes: AnyPublisher<Notification, Never> {
    NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        .receive(on: RunLoop.main)
        .eraseToAnyPublisher()
}

func audioOutputWasDisconnected(_ event: Notification) -> Bool {
    (event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
}
