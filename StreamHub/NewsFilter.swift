import Foundation

/// Settings → YouTube → "Hide news, weather and politics": videos whose title or channel is about
/// the news, the weather or politics are hidden (the same words as the desktop app).
enum NewsFilter {
    static let key = "streamhub.yt.hideNews"

    static var on: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    private static let topics = [
        "news", "breaking", "headlines?", "newscast", "anchor",
        "weather", "forecast", "meteorologists?", "radar", "storms?", "hurricanes?", "tornado(es)?",
        "blizzard", "snowstorm", "heat ?wave", "flood(ing)?", "wildfires?",
        "politics", "political", "politicians?", "elections?", "voters?", "voting", "ballots?",
        "campaign trail", "president(ial)?", "white house", "congress(man|woman)?", "senate", "senators?",
        "governor", "democrats?", "democratic party", "republicans?", "gop", "maga", "liberals?",
        "conservatives?", "left-wing", "right-wing", "trump", "biden", "harris", "obama", "vance",
        "pelosi", "desantis", "newsom", "aoc", "supreme court", "impeach(ment)?", "tariffs?",
        "border crisis", "immigration", "legislation", "lawmakers?", "midterms?", "inauguration",
  "military", "pentagon", "troops", "air ?strikes?", "missiles?", "invasion", "ceasefire",
  "sanctions", "ukraine", "gaza", "nato", "u\\.s\\. (strikes?|government|officials?)",
  "officials", "authorities", "police say", "sheriff", "suspect", "arrested", "shooting",
        "strikes? (on|against|in)", "iran(ian)?", "israel(i)?", "hamas", "hezbollah", "netanyahu",
        "supreme leader", "putin", "kremlin", "zelensky(y)?", "prime minister", "parliament",
        "state department", "secretary of state", "killed in", "death toll",
    ]

    private static let channels = [
        "cnn", "fox news", "fox business", "msnbc", "nbc news", "abc news", "cbs news", "bbc news",
        "sky news", "al jazeera", "reuters", "associated press", "pbs newshour", "newsnation",
        "the weather channel", "accuweather", "cnbc", "bloomberg", "the young turks", "daily wire",
        "newsmax", "livenow", "the hill", "wall street journal", "wsj", "washington post",
        "new york times", "guardian", "c-span", "politico", "vox", "the economist",
        "(fox|nbc|abc|cbs|cw)[ -]?\\d+", "[kw][a-z]{2,3}[ -]?(tv|\\d+)",
  "action news", "eyewitness",
        // network stations by city ("NBCLA", "CBS Philadelphia", "ABC7 Chicago")
        "(nbc|abc|cbs|cw)[a-z]{0,4}",
    ]

    private static let topicPattern = try? NSRegularExpression(
        pattern: "\\b(\(topics.joined(separator: "|")))\\b", options: [.caseInsensitive])
    private static let channelPattern = try? NSRegularExpression(
        pattern: "^(\(channels.joined(separator: "|")))\\b|\\b(news|weather|local ?\\d+)\\b", options: [.caseInsensitive])
    /// a TV station's call letters ("WPLG Local 10", "KHOU 11"): capitals only
    private static let callLetters = try? NSRegularExpression(pattern: "^[KW][A-Z]{3}\\b")

    private static func matches(_ pattern: NSRegularExpression?, _ text: String) -> Bool {
        guard let pattern, !text.isEmpty else { return false }
        return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Whether a video is about the news, the weather or politics, by its title and channel.
    static func isNews(title: String, channel: String) -> Bool {
        matches(topicPattern, title) || matches(channelPattern, channel) || matches(callLetters, channel)
    }
}
