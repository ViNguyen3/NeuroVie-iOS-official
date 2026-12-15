import SwiftUI

struct AssistantToolCardView: View {
    let card: AssistantToolCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch card {
            case .current(let weather):
                heading("Weather", icon: "cloud.sun")
                Text(weather.location).font(.headline)
                if let date = weather.dateLabel, !date.isEmpty {
                    Text(date).font(.caption).foregroundStyle(.secondary)
                }
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: weatherIcon(weather.icon)).font(.system(size: 38)).foregroundStyle(.blue)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(temperature(weather.temp)).font(.largeTitle.bold())
                        Text(weather.description?.isEmpty == false ? (weather.description ?? "") : (weather.condition ?? "Weather"))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                Divider()
                if let value = weather.feelsLike { metric("Feels like", temperature(value)) }
                if let value = weather.high { metric("High", temperature(value)) }
                if let value = weather.low { metric("Low", temperature(value)) }
                if let value = weather.humidity { metric("Humidity", number(value) + "%") }
                if let value = weather.windSpeed { metric("Wind", number(value) + " mph") }
            case .weekly(let forecast):
                heading("7-Day Forecast", icon: "calendar")
                Text(forecast.location).font(.headline)
                ForEach(Array(forecast.days.prefix(7).enumerated()), id: \.offset) { _, day in
                    Divider()
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: weatherIcon(day.icon)).foregroundStyle(.blue).frame(width: 28)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(day.day).font(.subheadline.weight(.semibold))
                            if let label = day.label { Text(label).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 3) {
                            if let high = day.high { Text("H " + temperature(high)).font(.subheadline.weight(.medium)) }
                            if let low = day.low { Text("L " + temperature(low)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            case .search(let search):
                heading("Search Results", icon: "magnifyingglass")
                Text(search.query).font(.subheadline).foregroundStyle(.secondary)
                ForEach(Array(search.results.prefix(5).enumerated()), id: \.offset) { _, result in
                    Divider()
                    VStack(alignment: .leading, spacing: 5) {
                        if let url = result.webURL {
                            Link(destination: url) {
                                Label(result.title, systemImage: "arrow.up.right.square")
                                    .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                            }
                            if let host = url.host { Text(host).font(.caption).foregroundStyle(.secondary) }
                        } else { Text(result.title).font(.subheadline.weight(.semibold)) }
                        if let description = result.description, !description.isEmpty {
                            Text(description).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            case .calculator(let calculation):
                heading("Calculator", icon: "function")
                Text(calculation.expression).font(.subheadline.monospaced()).textSelection(.enabled)
                Text(calculation.result).font(.title.bold().monospacedDigit()).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }
    private func heading(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.headline).accessibilityAddTraits(.isHeader)
    }
    private func metric(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }
            .font(.subheadline)
    }
    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
    private func temperature(_ value: Double) -> String { number(value) + "°F" }
    private func weatherIcon(_ key: String?) -> String {
        switch key {
        case "sun": return "sun.max.fill"
        case "rain": return "cloud.rain.fill"
        case "storm": return "cloud.bolt.rain.fill"
        case "snow": return "cloud.snow.fill"
        default: return "cloud.fill"
        }
    }
}
