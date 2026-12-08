import Accelerate
import AVFoundation
import Foundation
import os

public enum WaveformAnalyzer {
    private static let cache = OSAllocatedUnfairLock(initialState: [String: [Float]]())
    private static let maxCacheEntries = 256

    public static func analyze(url: URL, bucketCount: Int = 80) async -> [Float] {
        guard bucketCount > 0 else { return [] }
        let cacheKey = "\(url.path)#\(bucketCount)"
        if let cached = cache.withLock({ $0[cacheKey] }) {
            return cached
        }

        let result = await Task.detached(priority: .utility) { () -> [Float] in
            guard let file = try? AVAudioFile(forReading: url) else { return [] }
            let totalFrames = Int(max(0, file.length))
            guard totalFrames > 0 else { return [] }

            let framesPerBucket = max(1, totalFrames / bucketCount)
            var peaks = [Float](repeating: 0, count: bucketCount)

            // Fast strided seek-sampling for normal/long tracks (> ~6s): reads only 2048 frames per bucket
            // instead of decoding all 13M+ frames (~80x faster on full-length songs).
            let sampleWindow = 2048
            if framesPerBucket > sampleWindow * 4 {
                guard let buffer = AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat,
                    frameCapacity: AVAudioFrameCount(sampleWindow)
                ) else { return [] }

                for b in 0..<bucketCount {
                    let targetFrame = AVAudioFramePosition(b * framesPerBucket)
                    guard targetFrame < file.length else { break }
                    file.framePosition = targetFrame
                    let toRead = AVAudioFrameCount(min(Int64(sampleWindow), file.length - targetFrame))
                    do {
                        try file.read(into: buffer, frameCount: toRead)
                    } catch {
                        continue
                    }
                    let count = Int(buffer.frameLength)
                    if count > 0, let channelData = buffer.floatChannelData {
                        var peak: Float = 0
                        vDSP_maxmgv(channelData[0], 1, &peak, vDSP_Length(count))
                        peaks[b] = peak
                    }
                }
            } else {
                // Short track: sequential read in large 65,536-frame chunks with SIMD vDSP_maxmgv
                let chunkCapacity: AVAudioFrameCount = 65_536
                guard let buffer = AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat,
                    frameCapacity: chunkCapacity
                ) else { return [] }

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

                    var offset = 0
                    while offset < count {
                        let bucketIdx = min(bucketCount - 1, currentFrame / framesPerBucket)
                        let nextBucketStart = (bucketIdx == bucketCount - 1)
                            ? totalFrames
                            : (bucketIdx + 1) * framesPerBucket
                        let runLen = min(count - offset, max(1, nextBucketStart - currentFrame))

                        var segmentPeak: Float = 0
                        vDSP_maxmgv(samples.advanced(by: offset), 1, &segmentPeak, vDSP_Length(runLen))
                        if segmentPeak > peaks[bucketIdx] {
                            peaks[bucketIdx] = segmentPeak
                        }
                        offset += runLen
                        currentFrame += runLen
                    }
                }
            }

            let maxPeak = peaks.max() ?? 0
            if maxPeak > 0 {
                var scale = 1.0 / maxPeak
                var normalized = [Float](repeating: 0, count: bucketCount)
                vDSP_vsmul(peaks, 1, &scale, &normalized, 1, vDSP_Length(bucketCount))
                return normalized.map { min(1.0, $0) }
            }
            return peaks
        }.value

        if !result.isEmpty {
            cache.withLock { dict in
                if dict.count >= maxCacheEntries {
                    dict.removeAll(keepingCapacity: true)
                }
                dict[cacheKey] = result
            }
        }
        return result
    }
}
