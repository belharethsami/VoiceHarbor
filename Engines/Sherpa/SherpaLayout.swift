import Foundation

struct SherpaModelError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum SherpaLayout {
    /// All input paths are relative to the folder selected by the user. Keys
    /// in the result refer to remote files, values are sandbox filenames.
    static func detect(files: [String], hint: String = "") throws -> (paths: [String: String], options: [String: String]) {
        let flat = Set(files.filter { !$0.contains("/") && !$0.contains("\\") && !$0.hasPrefix(".") })
        let name = hint.lowercased()
        var paths: [String: String] = [:]
        var options: [String: String] = [:]
        func take(_ choices: [String], as local: String) throws {
            guard let found = choices.first(where: flat.contains) else {
                throw SherpaModelError("This export needs \(choices.joined(separator: " or ")).")
            }
            paths[found] = local
        }
        func graphs(_ stem: String) -> [String] {
            ["\(stem).int8.onnx", "\(stem).onnx", "\(stem).fp16.onnx"]
        }
        if flat.contains("unicode_indexer.bin") && flat.contains("voice.bin") {
            options["architecture"] = "supertonic"
            for (source, dest) in [("duration_predictor", "duration"), ("text_encoder", "encoder"),
                                   ("vector_estimator", "estimator"), ("vocoder", "vocoder")] {
                try take(graphs(source), as: dest + ".onnx")
            }
            for file in ["tts.json", "unicode_indexer.bin", "voice.bin"] { try take([file], as: file) }
            return (paths, options)
        }
        let rawPiper = flat.filter { $0.hasSuffix(".onnx") && flat.contains($0 + ".json") }
        if !flat.contains("tokens.txt"), !rawPiper.isEmpty {
            guard rawPiper.count == 1, let graph = rawPiper.first else {
                throw SherpaModelError("Choose a folder containing one Piper voice and its matching .onnx.json file.")
            }
            paths[graph] = "piper.onnx"
            paths[graph + ".json"] = "piper.onnx.json"
            options["architecture"] = "piper"
            if flat.contains("lexicon.txt") {
                paths["lexicon.txt"] = "lexicon.txt"
            } else if graph.lowercased().hasPrefix("en_us-") || name.contains("en_us") {
                options["addEnglishLexicon"] = "true"
            } else {
                throw SherpaModelError("This Piper voice requires a pronunciation lexicon for its language. Select a folder with lexicon.txt, or try the multilingual Supertonic download.")
            }
            return (paths, options)
        }
        try take(["tokens.txt"], as: "tokens.txt")
        if flat.contains("voices.bin") {
            let isKokoro = name.contains("kokoro") || flat.contains("lexicon-us-en.txt") && flat.contains("lexicon-zh.txt")
            guard isKokoro || name.contains("kitten") else {
                throw SherpaModelError("The voice table could belong to Kitten or Kokoro. Use a model manifest that identifies the architecture.")
            }
            options["architecture"] = isKokoro ? "kokoro" : "kitten"
            try take(["voices.bin"], as: "voices.bin")
        } else if name.contains("matcha") {
            options["architecture"] = "matcha"
        } else if name.contains("vits") || name.contains("piper") || name.contains("melo") {
            options["architecture"] = "vits"
        } else {
            throw SherpaModelError("Unknown speech architecture. Choose a supported sherpa-onnx export or a model manifest.")
        }

        var candidates = graphs("model")
        if options["architecture"] == "matcha" {
            candidates = graphs("acoustic_model") + graphs("model")
            let vocoders = flat.filter {
                $0.hasSuffix(".onnx") && ["vocoder", "vocos", "hifigan"].contains(where: $0.contains)
            }.sorted()
            guard vocoders.count == 1, let vocoder = vocoders.first else {
                throw SherpaModelError("Choose a Matcha folder with one compatible vocoder.")
            }
            paths[vocoder] = "vocoder.onnx"
            if !candidates.contains(where: flat.contains) {
                let acoustic = flat.filter { $0.hasSuffix(".onnx") && $0 != vocoder }
                if acoustic.count == 1 { candidates = Array(acoustic) }
            }
        } else if !candidates.contains(where: flat.contains) {
            let onnx = flat.filter { $0.hasSuffix(".onnx") }.sorted()
            if onnx.count == 1 { candidates = onnx }
        }
        try take(candidates, as: "model.onnx")
        if options["architecture"] == "kokoro", flat.contains("lexicon-us-en.txt"), flat.contains("lexicon-zh.txt") {
            paths["lexicon-us-en.txt"] = "lexicon-en.txt"
            paths["lexicon-zh.txt"] = "lexicon-zh.txt"
            options["lexicons"] = "lexicon-en.txt,lexicon-zh.txt"
        } else {
            let lexicons = ["lexicon.txt", "lexicon-en-us.txt", "lexicon-us-en.txt", "lexicon-zh.txt"]
            if lexicons.contains(where: flat.contains) {
                try take(lexicons, as: "lexicon.txt")
            } else if options["architecture"] == "kitten" || name.contains("en_us") || name.contains("en-us") {
                options["addEnglishLexicon"] = "true"
            } else {
                throw SherpaModelError("This voice needs a pronunciation lexicon for its language. Choose an export that includes one.")
            }
        }
        return (paths, options)
    }
}
