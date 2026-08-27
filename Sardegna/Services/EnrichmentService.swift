import Foundation

/// A short extra paragraph and a picture from Wikipedia's REST summary
/// endpoint. Content is CC BY-SA; the guide credits Wikipedia whenever it
/// uses this, both in the spoken line and under the photo.
actor EnrichmentService {

    private struct Summary {
        var extract: String
        var imageURL: URL?
    }

    private var cache: [String: Summary?] = [:]

    private struct RESTSummary: Decodable {
        struct Thumbnail: Decodable { var source: String }
        var extract: String?
        var thumbnail: Thumbnail?
        var type: String?
    }

    private func summary(title: String, language: Language) async -> Summary? {
        let key = "\(language.rawValue):\(title)"
        if let cached = cache[key] { return cached }

        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(language.wikipediaHost)/api/rest_v1/page/summary/\(encoded)")
        else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        // Wikipedia asks that clients identify themselves.
        request.setValue("Sardegna/1.0 (spoken road guide; personal use)",
                         forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                cache[key] = Summary?.none
                return nil
            }
            let decoded = try JSONDecoder().decode(RESTSummary.self, from: data)
            guard let extract = decoded.extract, !extract.isEmpty,
                  decoded.type != "disambiguation"
            else {
                cache[key] = Summary?.none
                return nil
            }
            let result = Summary(
                extract: Self.firstSentences(extract, 2),
                // The REST summary hands us a ready-made thumbnail, so
                // there is no second request and no image-licensing
                // guesswork on our side.
                imageURL: decoded.thumbnail.flatMap { URL(string: $0.source) }
            )
            cache[key] = result
            return result
        } catch {
            // Offline, timed out, or the page moved — not a problem. Not
            // cached either, so it can succeed later when the signal comes
            // back.
            return nil
        }
    }

    /// Two sentences of extra context, or nil when there is no connection.
    func extract(title: String, language: Language) async -> String? {
        await summary(title: title, language: language)?.extract
    }

    /// Just the picture, for the highlight list and the drive screen.
    func image(title: String, language: Language) async -> URL? {
        await summary(title: title, language: language)?.imageURL
    }

    /// The full lead paragraph, used as source material when writing an
    /// expanded story rather than as something to read out.
    func fullExtract(title: String, language: Language) async -> String? {
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(language.wikipediaHost)/api/rest_v1/page/summary/\(encoded)")
        else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Sardegna/1.0 (spoken road guide; personal use)",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let decoded = try? JSONDecoder().decode(RESTSummary.self, from: data)
        else { return nil }
        return decoded.extract
    }

    private static func firstSentences(_ text: String, _ count: Int) -> String {
        var sentences: [String] = []
        var buffer = ""
        for character in text {
            buffer.append(character)
            if character == "." || character == "!" || character == "?" {
                sentences.append(buffer.trimmingCharacters(in: .whitespaces))
                buffer = ""
                if sentences.count >= count { break }
            }
        }
        if sentences.isEmpty { return text }
        return sentences.joined(separator: " ")
    }
}
