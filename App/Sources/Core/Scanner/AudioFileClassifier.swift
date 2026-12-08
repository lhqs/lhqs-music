import Foundation

public enum AudioFileClassification: Equatable, Sendable {
    case supportedAudio
    case encrypted(format: String)
    case unsupportedAudio(format: String)
    case ignored
}

public enum AudioFileClassifier {
    public static let supportedExtensions: Set<String> = [
        "mp3", "flac", "m4a", "aac", "wav", "aiff", "aif", "alac", "caf"
    ]

    public static let encryptedExtensions: Set<String> = [
        "ncm", "qmc0", "qmc3", "qmcflac", "qmcogg", "mflac", "mgg",
        "mmp4", "kgm", "kgma", "vpr", "tm0", "tm2", "tm3", "tm6", "kwm"
    ]

    public static let unsupportedAudioExtensions: Set<String> = [
        "ogg", "opus", "ape", "wv", "wma", "dsf", "dff", "cue", "mpc", "m4b"
    ]

    public static func classify(url: URL) -> AudioFileClassification {
        classify(extension: url.pathExtension)
    }

    public static func classify(extension ext: String) -> AudioFileClassification {
        let lower = ext.lowercased()
        if supportedExtensions.contains(lower) {
            return .supportedAudio
        }
        if encryptedExtensions.contains(lower) {
            return .encrypted(format: lower)
        }
        if unsupportedAudioExtensions.contains(lower) {
            return .unsupportedAudio(format: lower)
        }
        return .ignored
    }
}
