import Foundation

// The backend owns tool execution; this model only decodes its display payload.
enum AssistantToolCard: Decodable {
    struct CurrentWeather: Decodable {
        let location: String
        let dateLabel: String?
        let condition: String?
        let description: String?
        let temp: Double
        let feelsLike: Double?
        let high: Double?
        let low: Double?
        let humidity: Double?
        let windSpeed: Double?
        let icon: String?
    }
    struct Forecast: Decodable {
        struct Day: Decodable {
            let day: String
            let high: Double?
            let low: Double?
            let label: String?
            let icon: String?
        }
        let location: String
        let days: [Day]
    }
    struct Search: Decodable {
        struct Result: Decodable {
            let title: String
            let url: String
            let description: String?
            var webURL: URL? {
                guard let components = URLComponents(string: url),
                      let scheme = components.scheme?.lowercased(),
                      ["https", "http"].contains(scheme),
                      let host = components.host, !host.isEmpty,
                      components.user == nil, components.password == nil else { return nil }
                return components.url
            }
        }
        let query: String
        let results: [Result]
    }
    struct Calculation: Decodable {
        let expression: String
        let result: String
    }
    case current(CurrentWeather)
    case weekly(Forecast)
    case search(Search)
    case calculator(Calculation)
    private enum Keys: String, CodingKey { case type, tool, data }
    private struct WeatherMode: Decodable { let mode: String }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func invalid() -> DecodingError {
            .dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unsupported assistant card"))
        }
        guard try c.decode(String.self, forKey: .type) == "tool_result" else { throw invalid() }
        switch try c.decode(String.self, forKey: .tool) {
        case "weather":
            switch try c.decode(WeatherMode.self, forKey: .data).mode {
            case "current": self = .current(try c.decode(CurrentWeather.self, forKey: .data))
            case "weekly":
                let forecast = try c.decode(Forecast.self, forKey: .data)
                guard !forecast.days.isEmpty else { throw invalid() }
                self = .weekly(forecast)
            default: throw invalid()
            }
        case "web_search":
            let search = try c.decode(Search.self, forKey: .data)
            guard !search.results.isEmpty else { throw invalid() }
            self = .search(search)
        case "calculator": self = .calculator(try c.decode(Calculation.self, forKey: .data))
        default: throw invalid()
        }
    }
}

// A malformed, absent or future card must never break the ordinary AI reply.
struct AssistantOptionalToolCard: Decodable {
    let value: AssistantToolCard?
    init(from decoder: Decoder) throws {
        value = try? AssistantToolCard(from: decoder)
    }
}
