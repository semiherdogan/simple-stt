enum TranscriptionEngineKind: String, CaseIterable, Sendable {
    case openAICompatible
    case appleDictation

    var displayName: String {
        switch self {
        case .openAICompatible: "OpenAI Compatible"
        case .appleDictation: "Apple (on device)"
        }
    }
}
