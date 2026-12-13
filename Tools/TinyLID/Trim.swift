import Foundation

@_cdecl("trim")
public func trim(_ data: UnsafePointer<Float>, _ count: Int, _ start: UnsafeMutablePointer<Int>) -> Int {
    let samples = Array(UnsafeBufferPointer(start: data, count: count))
    guard let analysis = AudioSilenceTrimmer.analyze(samples: samples, sampleRate: 16_000, minimumSpeechDuration: 0.16) else {
        return 0
    }
    let range = analysis.trimRange(sampleCount: count, sampleRate: 16_000) ?? 0..<count
    start.pointee = range.lowerBound
    return range.count
}
