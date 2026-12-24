import Speech

/// Writes down what is said in a video, on the iPhone itself. Nothing is sent anywhere.
enum Listener {
    /// Lines with their time in seconds, or an empty list when this iPhone can't do it.
    static func listen(to wav: Data, _ done: @escaping ([[Any]]) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized,
                      let ear = [SFSpeechRecognizer(locale: .current), SFSpeechRecognizer(locale: Locale(identifier: "en-US"))]
                          .compactMap({ $0 }).first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable })
                else { NSLog("Mise: no on-device speech"); return done([]) }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
                do { try wav.write(to: file) } catch { return done([]) }
                let ask = SFSpeechURLRecognitionRequest(url: file)
                ask.requiresOnDeviceRecognition = true
                ask.shouldReportPartialResults = true
                ask.addsPunctuation = true
                var lines: [[Any]] = [], heardTo = -1.0, finished = false, last = Date()
                var task: SFSpeechRecognitionTask?
                func finish() {
                    guard !finished else { return }
                    finished = true; task?.cancel(); try? FileManager.default.removeItem(at: file); done(lines)
                }
                // each pause closes one stretch of speech; keep every stretch, not only the last
                func keep(_ t: SFTranscription) {
                    var words: [String] = [], start = 0.0
                    for s in t.segments where s.timestamp > heardTo {
                        if words.isEmpty { start = s.timestamp }
                        words.append(s.substring)
                        heardTo = s.timestamp
                        if words.count >= 14 { lines.append([start, words.joined(separator: " ")]); words = [] }
                    }
                    if !words.isEmpty { lines.append([start, words.joined(separator: " ")]) }
                }
                task = ear.recognitionTask(with: ask) { result, error in
                    last = Date()
                    if let result, result.isFinal || result.speechRecognitionMetadata != nil { keep(result.bestTranscription) }
                    if let error { NSLog("Mise: speech ended: \(error)") }
                    if error != nil || result?.isFinal == true { finish() }
                }
                Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { t in
                    if finished { t.invalidate() } else if Date().timeIntervalSince(last) > 45 { t.invalidate(); finish() }
                }
            }
        }
    }
}
