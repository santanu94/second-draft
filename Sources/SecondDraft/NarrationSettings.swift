import SwiftUI
import SecondDraftControl

struct NarrationSettings: View {
    @ObservedObject var narrator: Narrator
    @State private var enteredKey = ""
    @State private var feedback = ""
    var body: some View {
        Form {
            Section("Narration engine") {
                Picker("Preferred narrator", selection: Binding(get: { narrator.provider }, set: { narrator.changeProvider($0) })) {
                    ForEach(NarrationProvider.allCases.filter { $0 != .assistant || narrator.provider == .assistant }) { Text($0.title).tag($0) }
                }
                Picker("Documentary voice", selection: Binding(get: { narrator.documentaryVoice }, set: { narrator.changeDocumentaryVoice($0) })) {
                    ForEach(DocumentaryClient.voices, id: \.self) { Text($0.capitalized).tag($0) }
                }
                Text("OpenAI voices are AI-generated. Spoken script passages are sent to OpenAI for audio generation and API usage is billed separately from ChatGPT. macOS narration works offline.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("OpenAI API key") {
                Label(narrator.hasAPIKey ? "API key configured" : "API key required", systemImage: narrator.hasAPIKey ? "checkmark.circle.fill" : "key")
                    .foregroundStyle(narrator.hasAPIKey ? Color.green : .secondary)
                SecureField("Paste your OpenAI API key", text: $enteredKey)
                HStack {
                    Button("Save key") {
                        do {
                            try narrator.configureAPIKey(enteredKey); enteredKey = ""; narrator.changeProvider(.openAI)
                            feedback = "API key saved in macOS Keychain."
                        } catch { feedback = error.localizedDescription }
                    }.disabled(enteredKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Remove key", role: .destructive) {
                        do { try narrator.clearAPIKey(); enteredKey = ""; feedback = "Stored API key removed." }
                        catch { feedback = error.localizedDescription }
                    }.disabled(!narrator.hasAPIKey)
                    Spacer()
                    Link("Manage API keys", destination: URL(string: "https://platform.openai.com/api-keys")!)
                }
                if !feedback.isEmpty { Text(feedback).font(.caption).foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped).frame(width: 490).padding(12)
    }
}
