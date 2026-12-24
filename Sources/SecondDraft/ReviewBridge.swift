import Foundation
import Darwin
import SecondDraftControl

// A private per-user directory connects the local MCP process to the native app.
// The exclusive lock prevents two app instances from handling the same request.
@MainActor
final class ReviewBridge {
    private let directory = ControlDirectory()
    private var lockFD: Int32 = -1
    private var timer: Timer?

    func start(model: ReviewModel) {
        guard timer == nil else { return }
        do {
            try directory.prepare()
            lockFD = Darwin.open(directory.lock.path, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
            guard lockFD >= 0 else { return }
            guard flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { Darwin.close(lockFD); lockFD = -1; return }
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self, weak model] _ in
                Task { @MainActor in if let self, let model { self.process(model) } }
            }
            process(model)
        } catch { model.status = "MCP control could not start. \(error.localizedDescription)" }
    }

    private func process(_ model: ReviewModel) {
        let manager = FileManager.default
        guard let paths = try? manager.contentsOfDirectory(at: directory.root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { return }
        for path in paths {
            guard path.lastPathComponent.hasSuffix(".request.json") || path.lastPathComponent.hasSuffix(".response.json") || path.lastPathComponent.hasSuffix(".processing.json") else { continue }
            let stem = path.lastPathComponent.components(separatedBy: ".")[0]
            guard let id = UUID(uuidString: stem), let info = try? path.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]), info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            if let modified = info.contentModificationDate, modified < Date().addingTimeInterval(-120) { try? manager.removeItem(at: path); continue }
            guard path.lastPathComponent.hasSuffix(".request.json") else { continue }
            let request: ReviewRequest
            do { request = try JSONDecoder().decode(ReviewRequest.self, from: Data(contentsOf: path)) }
            catch { try? manager.removeItem(at: path); continue }
            guard request.id == id, request.deadline > Date() else { try? manager.removeItem(at: path); continue }
            let claimed = directory.root.appendingPathComponent("\(id.uuidString).processing.json")
            do { try manager.moveItem(at: path, to: claimed) } catch { continue }
            let result = model.handleReviewRequest(request)
            try? JSONEncoder().encode(result).write(to: directory.response(id), options: .atomic)
            // A claimed request will never be applied twice, even after an app restart.
            try? manager.removeItem(at: claimed)
        }
    }
    deinit { timer?.invalidate(); if lockFD >= 0 { Darwin.close(lockFD) } }
}
