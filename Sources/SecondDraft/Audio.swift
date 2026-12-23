import AVFoundation
import Speech
import Foundation
import SwiftUI

@MainActor
final class Narrator: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var passages: [ScriptBlock] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var spokenRange: NSRange?
    @Published var voiceID = UserDefaults.standard.string(forKey: "voiceID") ?? ""
    @Published var speed = UserDefaults.standard.object(forKey: "speed") as? Double ?? 1.0
    @Published var error: String?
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
    }
    func load(_ blocks: [ScriptBlock]) {
        stop(); passages = blocks; index = 0; offset = 0; spokenRange = nil
    }
    func toggle() { playing ? pause() : play() }
    func play() {
        guard !playing, let current else { return }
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
        guard playing else { return }
        playing = false
        currentUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
    }
    func stop() { pause(); offset = 0; spokenRange = nil }
    func seek(_ position: Int) {
        guard !passages.isEmpty else { return }
        let resume = playing
        stop(); index = min(max(0, position), passages.count - 1)
        if resume { play() }
    }
    func seek(line: Int) {
        if let position = passages.firstIndex(where: { $0.id == line }) { seek(position) }
    }
    func changeVoice(_ id: String) {
        let resume = playing; pause(); voiceID = id
        UserDefaults.standard.set(id, forKey: "voiceID")
        if resume { play() }
    }
    func changeSpeed(_ value: Double) {
        let resume = playing; pause(); speed = value
        UserDefaults.standard.set(value, forKey: "speed")
        if resume { play() }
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
