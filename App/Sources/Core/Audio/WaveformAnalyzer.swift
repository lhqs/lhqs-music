import AVFoundation
import Foundation

public enum WaveformAnalyzer {
    public static func analyze(url: URL, bucketCount: Int = 80) async -> [Float] {
        guard bucketCount > 0 else { return [] }
        return await Task.detached(priority: .utility) {
            guard let file = try? AVAudioFile(forReading: url) else { return [] }
            let totalFrames = AVAudioFrameCount(max(0, file.length))
            guard totalFrames > 0 else { return [] }

            let framesPerBucket = max(1, Int(totalFrames) / bucketCount)
            let chunkCapacity: AVAudioFrameCount = 4096
            guard let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat,
                frameCapacity: chunkCapacity
            ) else {
                return []
            }

            var peaks = [Float](repeating: 0, count: bucketCount)
            var currentFrame = 0

            while file.framePosition < file.length {
                do {
                    try file.read(into: buffer)
                } catch {
                    break
                }
                let count = Int(buffer.frameLength)
                guard count > 0, let channelData = buffer.floatChannelData else { break }

                let samples = channelData[0]
                for i in 0..<count {
                    let bucketIdx = min(bucketCount - 1, currentFrame / framesPerBucket)
                    let amp = abs(samples[i])
                    if amp > peaks[bucketIdx] {
                        peaks[bucketIdx] = amp
                    }
                    currentFrame += 1
                }
            }

            let maxPeak = peaks.max() ?? 0
            if maxPeak > 0 {
                return peaks.map { min(1.0, $0 / maxPeak) }
            }
            return peaks
        }.value
    }
}
