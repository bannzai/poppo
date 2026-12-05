#if DEBUG
import AVFoundation
import CoreMedia
import Foundation
import ImageIO
import Testing

@testable import Poppo

/// 一時的な調査用: 録画の映像ごとの画素の並びの差と、選んだ時刻の Vision の読み取りを標準出力に出す
private nonisolated final class ProbeBundleLocator {}

@Test(.timeLimit(.minutes(20)))
func probeDumpScrollVideos() async throws {
    for name in ["bubble-blue-english", "bubble-green-japanese", "bubble-time-inside-french", "thread-dark-spanish", "thread-light-english", "thread-light-japanese"] {
        let url = try #require(Bundle(for: ProbeBundleLocator.self).url(forResource: "chat-screen-sample-\(name).png", withExtension: nil))
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let lines = try await recognizeTextLines(image: image)
        let data = try JSONSerialization.data(withJSONObject: ["name": "static-" + name, "frames": [["t": 0.0, "lines": lines.map { ["text": $0.text, "x": $0.boundingBox.minX, "y": $0.boundingBox.minY, "w": $0.boundingBox.width, "h": $0.boundingBox.height] }]]])
        print("[probe-dump] \(data.base64EncodedString())")
    }
    if ProcessInfo.processInfo.environment["PROBE_STATIC_ONLY"] == nil { return }
    let bundle = Bundle(for: ProbeBundleLocator.self)
    let names = [
        "thread-dark-english", "thread-dark-japanese", "thread-dark-spanish", "thread-dark-french",
        "thread-light-english", "thread-light-japanese", "thread-light-spanish", "thread-light-french",
        "bubble-green-english", "bubble-green-japanese", "bubble-green-spanish", "bubble-green-french",
    ]
    let visionTimes: [Double] = [0, 2, 3.6, 4.0, 4.4, 4.6, 5.0, 6, 7, 7.6, 8.0, 8.4, 8.6, 9.0, 9.6, 10, 11, 12]
    for name in names {
        let url = try #require(bundle.url(forResource: "capture-video-scroll-\(name).mp4", withExtension: nil))
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        #expect(reader.startReading())
        var previous: [UInt8]?
        var frames: [[String: Any]] = []
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
            let image = try makeCGImage(pixelBuffer: pixelBuffer)
            let fingerprint = screenFingerprint(image: image) ?? []
            var entry: [String: Any] = ["t": time]
            if let previous {
                let diffs = zip(previous, fingerprint).map { abs(Int($0) - Int($1)) }
                entry["meanDiff"] = Double(diffs.reduce(0, +)) / Double(max(diffs.count, 1))
                entry["maxDiff"] = diffs.max() ?? 0
                entry["over8"] = diffs.filter { $0 > 8 }.count
                entry["equal"] = previous == fingerprint
            }
            previous = fingerprint
            if visionTimes.contains(where: { abs($0 - time) < 0.05 }) {
                let lines = try await recognizeTextLines(image: image)
                entry["lines"] = lines.map { ["text": $0.text, "x": $0.boundingBox.minX, "y": $0.boundingBox.minY, "w": $0.boundingBox.width, "h": $0.boundingBox.height] }
            }
            frames.append(entry)
        }
        let data = try JSONSerialization.data(withJSONObject: ["name": name, "frames": frames])
        print("[probe-dump] \(data.base64EncodedString())")
    }
}
#endif
