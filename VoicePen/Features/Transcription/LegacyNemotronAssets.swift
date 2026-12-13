import Foundation

nonisolated enum LegacyNemotronAssets {
    private static let paths = [
        "metadata.json",
        "decoder.mlmodelc/analytics/coremldata.bin",
        "decoder.mlmodelc/coremldata.bin",
        "decoder.mlmodelc/model.mil",
        "decoder.mlmodelc/weights/weight.bin",
        "decoder_joint.mlmodelc/analytics/coremldata.bin",
        "decoder_joint.mlmodelc/coremldata.bin",
        "decoder_joint.mlmodelc/model.mil",
        "decoder_joint.mlmodelc/weights/weight.bin",
        "encoder/encoder_int8.mlmodelc/analytics/coremldata.bin",
        "encoder/encoder_int8.mlmodelc/coremldata.bin",
        "encoder/encoder_int8.mlmodelc/model.mil",
        "encoder/encoder_int8.mlmodelc/weights/weight.bin",
        "joint.mlmodelc/analytics/coremldata.bin",
        "joint.mlmodelc/coremldata.bin",
        "joint.mlmodelc/model.mil",
        "joint.mlmodelc/weights/weight.bin",
        "tokenizer.json"
    ]

    static func removeManagedFiles(in directory: URL) {
        let fileManager = FileManager.default
        for path in paths {
            let url = directory.appendingPathComponent(path)
            let parents = path.split(separator: "/").dropLast()
            var prefix = directory
            var safe = true
            for component in parents {
                prefix.appendPathComponent(String(component))
                if (try? fileManager.attributesOfItem(atPath: prefix.path)[.type]) as? FileAttributeType != .typeDirectory {
                    safe = false
                    break
                }
            }
            guard safe, (try? fileManager.attributesOfItem(atPath: url.path)[.type]) as? FileAttributeType == .typeRegular else { continue }
            try? fileManager.removeItem(at: url)
        }
    }
}
