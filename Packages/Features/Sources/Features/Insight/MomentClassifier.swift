import Foundation
import Model
import Sources

/// The rules that turn a moment's evidence into a guess, or into nothing (#267). Most moments are
/// nothing: a street, a friend, a sunset. A guess needs the photos to show the thing (coffee,
/// a plate of food, a boarding pass) and, for a name, a matching place within a short walk.
enum MomentClassifier {
    /// Labels below this are noise.
    static let labelThreshold = 0.3
    /// How close a place must be to be the one in the photos, in metres.
    static let placeRadius = 80.0

    /// Words in Vision's labels that point at each kind of keepsake. Matched against each label's
    /// words, so "coffee", "iced_coffee" and "coffee_cup" all count.
    static let coffeeWords: Set = ["coffee", "espresso", "latte", "cappuccino", "cafe", "mocha", "teapot"]
    static let foodWords: Set = [
        "food", "meal", "dish", "pizza", "sushi", "burger", "hamburger", "pasta", "noodle", "noodles",
        "salad", "dessert", "cake", "steak", "curry", "sandwich", "taco", "ramen", "dumpling",
        "pastry", "croissant", "bread", "brunch", "breakfast", "dinner", "lunch", "seafood", "tableware",
    ]
    static let flightWords: Set = ["airplane", "aircraft", "airliner", "jet", "aeroplane", "airport"]

    /// Whether the evidence so far is worth asking MapKit about: looking up places for every
    /// moment would be slow and wasteful, and a moment that shows no food, coffee, plane or
    /// ticket has nothing to name.
    static func wantsPlaces(_ evidence: MomentEvidence) -> Bool {
        !matching(coffeeWords, in: evidence).isEmpty
            || !matching(foodWords, in: evidence).isEmpty
            || !matching(flightWords, in: evidence).isEmpty
            || isCinemaTicket(evidence.text)
    }

    /// The guess for a moment, or nil when there's nothing to keep.
    static func guess(_ evidence: MomentEvidence, airlines: AirlineCatalog = .shared) -> MomentGuess? {
        if let flight = boardingPass(evidence.text, airlines: airlines) {
            return MomentGuess(kind: .airlines, name: flight.airline, confidence: 0.9, reasons: [
                "A boarding pass in the photos: \(flight.number)",
            ])
        }
        if isCinemaTicket(evidence.text) {
            return MomentGuess(kind: .films, name: nil, confidence: 0.75, reasons: ["A cinema ticket in the photos"])
        }
        let coffee = matching(coffeeWords, in: evidence)
        let food = matching(foodWords, in: evidence)
        let near = evidence.places.filter { $0.metres <= placeRadius }
        let cafe = near.first { $0.kind == .cafe || $0.kind == .bakery }
        let restaurant = near.first { $0.kind == .restaurant || $0.kind == .bar }

        if let top = coffee.first {
            if let cafe {
                return MomentGuess(kind: .cafes, name: cafe.name, confidence: 0.85, reasons: [
                    "The photos show \(top)", "\(cafe.name) is \(Int(cafe.metres)) m away",
                ])
            }
            return MomentGuess(kind: .cafes, name: nil, confidence: 0.4, reasons: [
                "The photos show \(top)", "No café found nearby",
            ])
        }
        if let top = food.first {
            if let restaurant {
                return MomentGuess(kind: .restaurants, name: restaurant.name, confidence: 0.85, reasons: [
                    "The photos show \(top)", "\(restaurant.name) is \(Int(restaurant.metres)) m away",
                ])
            }
            if let cafe {
                return MomentGuess(kind: .cafes, name: cafe.name, confidence: 0.6, reasons: [
                    "The photos show \(top)", "\(cafe.name), a café, is \(Int(cafe.metres)) m away",
                ])
            }
            return MomentGuess(kind: .restaurants, name: nil, confidence: 0.35, reasons: [
                "The photos show \(top)", "No restaurant found nearby",
            ])
        }
        if let top = matching(flightWords, in: evidence).first,
           near.contains(where: { $0.kind == .airport })
        {
            return MomentGuess(kind: .airlines, name: nil, confidence: 0.5, reasons: [
                "The photos show \(top)", "At an airport",
            ])
        }
        return nil
    }

    // MARK: - Labels

    /// The labels above the threshold with a word from `words`, most confident first.
    static func matching(_ words: Set<String>, in evidence: MomentEvidence) -> [String] {
        evidence.labels(above: labelThreshold)
            .filter { label, _ in !words.isDisjoint(with: label.lowercased().split(separator: "_").map(String.init)) }
            .map(\.0)
    }

    // MARK: - Text

    /// A flight found on a boarding pass: its number, and the airline when the code is known.
    struct Flight: Equatable {
        let number: String
        let airline: String?
    }

    /// A boarding pass: the words a pass prints, and a flight number whose code is a known airline.
    static func boardingPass(_ lines: [String], airlines: AirlineCatalog = .shared) -> Flight? {
        let text = lines.joined(separator: " ").uppercased()
        let looksLikePass = text.contains("BOARDING") || (text.contains("GATE") && text.contains("SEAT"))
        guard looksLikePass else { return nil }
        let pattern = /\b([A-Z][A-Z0-9]|[A-Z0-9][A-Z])\s?(\d{2,4})\b/
        for match in text.matches(of: pattern) {
            let code = String(match.output.1)
            if let airline = airlines.airline(iata: code) {
                return Flight(number: "\(code) \(match.output.2)", airline: airline.name)
            }
        }
        return nil
    }

    /// A cinema ticket: a screen with a seat or row, or a cinema's own words.
    static func isCinemaTicket(_ lines: [String]) -> Bool {
        let text = lines.joined(separator: " ").uppercased()
        let screen = text.contains("SCREEN") && (text.contains("SEAT") || text.contains("ROW"))
        return screen || text.contains("CINEMA") || text.contains("IMAX")
    }
}
