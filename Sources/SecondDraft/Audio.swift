import AVFoundation
import Speech
import Foundation
import SwiftUI
import SecondDraftControl

@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published private(set) var passages: [ScriptBlock] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var spokenRange: NSRange?
    @Published var voiceID = UserDefaults.standard.string(forKey: "voiceID") ?? ""
    @Published var speed = UserDefaults.standard.object(forKey: "speed") as? Double ?? 1.0
    @Published var error: String?
    @Published private(set) var preparing = false
    @Published private(set) var provider = NarrationProvider(rawValue: UserDefaults.standard.string(forKey: "narrationProvider") ?? "") ?? .macOS
    @Published private(set) var documentaryVoice = UserDefaults.standard.string(forKey: "documentaryVoice") ?? "cedar"
    @Published private(set) var hasAPIKey = false
    private var apiKey: String?
    private let documentary = DocumentaryClient()
    private let clips = NSCache<NSString, NSData>()
    private var cloudPlayer: AVAudioPlayer?
    private var cloudRun = UUID()
    private var cloudTask: Task<Void, Never>?
    private var renderTask: Task<Data, Error>?
    private var nextRender: (key: String, task: Task<Data, Error>)?
    private var cloudClip: DocumentaryClip?

    let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    private let synthesizer = AVSpeechSynthesizer()
    private var currentUtterance: AVSpeechUtterance?
    private var offset = 0
    private var utteranceOffset = 0
    var current: ScriptBlock? { passages.indices.contains(index) ? passages[index] : nil }

    override init() {
        super.init()
        synthesizer.delegate = self
        clips.totalCostLimit = 24_000_000
        refreshAPIKey()
    }
    func load(_ blocks: [ScriptBlock]) {
        endReview(); passages = blocks; index = 0; offset = 0; spokenRange = nil
    }
    func toggle() { (playing || preparing) ? pause() : play() }
    func refreshAPIKey() { apiKey = VoiceKeychain.load(); hasAPIKey = !(apiKey?.isEmpty ?? true) }
    func configureAPIKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DocumentaryError.missingKey }
        try VoiceKeychain.save(trimmed); refreshAPIKey()
    }
    func clearAPIKey() throws { pause(); try VoiceKeychain.remove(); refreshAPIKey(); clearCloudAudio() }
    func changeProvider(_ value: NarrationProvider, persist: Bool = true) {
        guard value != provider else { return }
        let resume = playing || preparing
        pause(); clearCloudAudio(); provider = value
        if persist { UserDefaults.standard.set(value.rawValue, forKey: "narrationProvider") }
        error = nil
        if resume { play() }
    }
    func changeDocumentaryVoice(_ value: String) {
        guard DocumentaryClient.voices.contains(value), value != documentaryVoice else { return }
        let resume = playing || preparing
        pause(); clearCloudAudio(); documentaryVoice = value
        UserDefaults.standard.set(value, forKey: "documentaryVoice")
        if resume { play() }
    }

    func play() {
        guard !playing, !preparing, let current else { return }
        error = nil
        if provider == .assistant { return }
        if provider == .openAI { playCloud(current); return }
        let full = current.text as NSString
        if offset >= full.length { offset = 0 }
        let text = full.substring(from: offset)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(identifier: voiceID) ?? voices.first(where: { $0.quality == .premium && $0.language == "en-US" }) ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(speed) * 0.91))
        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.22
        utteranceOffset = offset
        currentUtterance = utterance
        playing = true
        synthesizer.speak(utterance)
    }
    func pause() {
        if provider == .openAI {
            cloudPlayer?.pause(); cloudRun = UUID(); cloudTask?.cancel(); cloudTask = nil
            renderTask?.cancel(); renderTask = nil; nextRender?.task.cancel(); nextRender = nil
            preparing = false; playing = false; return
        }
        guard playing else { return }
        playing = false
        currentUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
    }
    func stop() { pause(); cloudPlayer?.stop(); cloudPlayer = nil; cloudClip = nil; offset = 0; spokenRange = nil }
    func clearCloudAudio() {
        cloudRun = UUID(); cloudTask?.cancel(); renderTask?.cancel(); nextRender?.task.cancel()
        cloudTask = nil; renderTask = nil; nextRender = nil; cloudPlayer?.stop(); cloudPlayer = nil
        cloudClip = nil; clips.removeAllObjects(); preparing = false
    }
    func endReview() { stop(); clearCloudAudio(); error = nil }

    func seek(_ position: Int) {
        guard !passages.isEmpty else { return }
        let resume = playing || preparing
        stop(); index = min(max(0, position), passages.count - 1)
        if resume { play() }
    }
    func seek(line: Int) {
        if let position = passages.firstIndex(where: { $0.id == line }) { seek(position) }
    }
    func changeVoice(_ id: String) {
        let resume = playing || preparing; pause(); voiceID = id
        UserDefaults.standard.set(id, forKey: "voiceID")
        if resume { play() }
    }
    func changeSpeed(_ value: Double) {
        let resume = playing || preparing; pause(); speed = value
        UserDefaults.standard.set(value, forKey: "speed")
        if let player = cloudPlayer { player.rate = Float(value) }
        if resume { play() }
    }
    private func cacheKey(_ clip: DocumentaryClip) -> String { "\(documentaryVoice)\n\(clip.text)" }
    private func clip(for block: ScriptBlock) -> DocumentaryClip? {
        let units = DocumentaryClip.sentences(in: block.text)
        return units.first { NSMaxRange($0.range) > offset } ?? units.first
    }
    private func nextClip(after clip: DocumentaryClip) -> DocumentaryClip? {
        if let current, let next = DocumentaryClip.sentences(in: current.text).first(where: { $0.range.location >= NSMaxRange(clip.range) }) { return next }
        if passages.indices.contains(index + 1) { return DocumentaryClip.sentences(in: passages[index + 1].text).first }
        return nil
    }
    private func prefetch(after clip: DocumentaryClip, key: String) {
        guard let next = nextClip(after: clip) else { return }
        let id = cacheKey(next); guard clips.object(forKey: id as NSString) == nil, nextRender?.key != id else { return }
        nextRender?.task.cancel()
        let client = documentary, voice = documentaryVoice
        nextRender = (id, Task { try await client.generate(text: next.text, voice: voice, key: key) })
    }
    private func playCloud(_ block: ScriptBlock) {
        guard let key = apiKey, !key.isEmpty else { error = DocumentaryError.missingKey.localizedDescription; return }
        guard let clip = clip(for: block) else { return }
        if let player = cloudPlayer, cloudClip == clip {
            player.rate = Float(speed); playing = player.play()
            if playing { prefetch(after: clip, key: key) }
            return
        }
        cloudPlayer?.stop(); cloudPlayer = nil; cloudClip = clip; offset = clip.range.location; spokenRange = clip.range
        let id = cacheKey(clip), run = UUID(); cloudRun = run; preparing = true
        let cached = clips.object(forKey: id as NSString) as Data?
        let task: Task<Data, Error>?
        if cached != nil { task = nil }
        else if let queued = nextRender, queued.key == id { task = queued.task; nextRender = nil }
        else {
            nextRender?.task.cancel(); nextRender = nil
            let client = documentary, voice = documentaryVoice
            task = Task { try await client.generate(text: clip.text, voice: voice, key: key) }
        }
        renderTask = task
        cloudTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let data: Data
                if let cached { data = cached }
                else if let task { data = try await task.value }
                else { throw DocumentaryError.invalidAudio }
                guard self.cloudRun == run, !Task.isCancelled else { return }
                self.clips.setObject(data as NSData, forKey: id as NSString, cost: data.count)
                let player = try AVAudioPlayer(data: data); player.delegate = self; player.enableRate = true; player.rate = Float(self.speed)
                self.cloudPlayer = player; self.renderTask = nil; self.cloudTask = nil; self.preparing = false; self.playing = player.play()
                if !self.playing { self.error = DocumentaryError.invalidAudio.localizedDescription; return }
                self.prefetch(after: clip, key: key)
            } catch {
                guard self.cloudRun == run, !Task.isCancelled else { return }
                self.preparing = false; self.playing = false; self.renderTask = nil; self.cloudTask = nil
                self.error = error.localizedDescription
            }
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.cloudPlayer === player, let clip = self.cloudClip, self.playing else { return }
            self.cloudPlayer = nil; self.cloudClip = nil; self.playing = false
            guard flag, let current = self.current else { self.error = DocumentaryError.invalidAudio.localizedDescription; return }
            self.offset = NSMaxRange(clip.range); self.spokenRange = nil
            if DocumentaryClip.sentences(in: current.text).contains(where: { $0.range.location >= self.offset }) { self.play() }
            else if self.index + 1 < self.passages.count { self.index += 1; self.offset = 0; self.play() }
            else { self.offset = 0; self.nextRender?.task.cancel(); self.nextRender = nil }
        }
    }
    func currentAnchor() -> Anchor? {
        guard let current else { return nil }
        let full = current.text as NSString
        let position = min(offset, max(0, full.length - 1))
        var sentence: NSRange?
        full.enumerateSubstrings(in: NSRange(location: 0, length: full.length), options: [.bySentences, .substringNotRequired]) { _, range, _, stop in
            if NSLocationInRange(position, range) { sentence = range; stop.pointee = true }
        }
        let range = sentence ?? NSRange(location: 0, length: full.length)
        return Anchor(line: current.id, start: range.location, length: range.length, quote: full.substring(with: range))
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.currentUtterance === utterance, self.playing else { return }
            self.offset = self.utteranceOffset + characterRange.location
            self.spokenRange = NSRange(location: self.offset, length: characterRange.length)
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.currentUtterance === utterance else { return }
            self.currentUtterance = nil; self.playing = false; self.offset = 0; self.spokenRange = nil
            if self.index + 1 < self.passages.count { self.index += 1; self.play() }
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.currentUtterance === utterance else { return }
            self.currentUtterance = nil; self.playing = false
        }
    }
}

@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var recording = false
    @Published private(set) var transcript = ""
    @Published var status = ""
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = UUID()
    private var tapInstalled = false

    func start() async {
        guard !recording else { return }
        let token = UUID(); generation = token; transcript = ""; status = "Requesting microphone access…"
        let permission = await AVCaptureDevice.requestAccess(for: .audio)
        guard generation == token else { return }
        guard permission else { status = "Microphone permission denied. Enable it in System Settings or use macOS Dictation in the comment field."; return }
        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard generation == token else { return }
        guard authorization == .authorized else { status = "Speech recognition permission is needed. You can also use macOS Dictation in the comment field."; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en_US")), recognizer.isAvailable else {
            status = "Speech recognition is unavailable. Use macOS Dictation in the comment field."; return
        }
        let audioRequest = SFSpeechAudioBufferRecognitionRequest()
        audioRequest.shouldReportPartialResults = true
        audioRequest.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        audioRequest.taskHint = .dictation
        request = audioRequest
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { status = "No microphone is available."; request = nil; return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in audioRequest.append(buffer) }
        tapInstalled = true
        do {
            engine.prepare(); try engine.start(); recording = true; status = "Listening…"
            task = recognizer.recognitionTask(with: audioRequest) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    if let result { self.transcript = result.bestTranscription.formattedString }
                    if result?.isFinal == true { self.stop(); self.status = "Dictation complete." }
                    else if let error { self.stop(); self.status = "Dictation ended: \(error.localizedDescription)" }
                }
            }
        } catch { stop(); status = "Could not start the microphone: \(error.localizedDescription)" }
    }
    func stop() {
        generation = UUID()
        if engine.isRunning { engine.stop() }
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio(); task?.cancel(); request = nil; task = nil
        recording = false
        if status == "Listening…" { status = "Dictation paused." }
    }
}
