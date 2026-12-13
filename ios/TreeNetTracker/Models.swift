import Foundation
import CoreLocation

struct TreeNetDB: Decodable {
    let generated: String
    let reference: Reference
    let radiusMi: Double
    let weights: [String: Double]
    let categories: [String: String]
    let candidates: [Candidate]
    let excluded: [Excluded]
    let rankings: Rankings

    static func load() -> TreeNetDB {
        guard let url = Bundle.main.url(forResource: "treenets", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            fatalError("treenets.json missing from bundle")
        }
        do {
            return try JSONDecoder().decode(TreeNetDB.self, from: data)
        } catch {
            fatalError("Could not decode treenets.json: \(error)")
        }
    }

    func candidate(_ id: String) -> Candidate? { candidates.first { $0.id == id } }
    func overallRank(of id: String) -> Int? { rankings.overall.firstIndex(of: id).map { $0 + 1 } }
}

struct Reference: Decodable {
    let name: String
    let lat: Double
    let lon: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct Rankings: Decodable {
    let overall: [String]
    let views: [String]
    let height: [String]
}

struct Excluded: Decodable, Identifiable {
    let name: String
    let why: String
    let url: String
    var id: String { name }
}

struct Source: Decodable, Identifiable {
    let title: String
    let url: String
    let date: String
    let platform: String
    var id: String { url + title }
}

struct LocationInfo: Decodable {
    let type: String
    let lat: Double?
    let lon: Double?
    let radiusKm: Double?
    let reasoning: String
    let confidence: String

    var coordinate: CLLocationCoordinate2D? {
        guard let lat, let lon else { return nil }
        return .init(latitude: lat, longitude: lon)
    }
}

struct Scores: Decodable {
    let height: Double?
    let views: Double?
    let viewDistance: Double?
    let configuration: Double?
    let environment: Double?
    let access: Double?
}

struct ScoreResult: Decodable {
    let weighted: Double?
    let coverage: Double
    let note: String
}

struct Candidate: Decodable, Identifiable {
    let id: String
    let name: String
    let region: String
    let category: Int
    let location: LocationInfo
    let heightFt: Double?
    let heightNote: String
    let viewType: String
    let viewDescription: String
    let configuration: String
    let environment: String
    let access: String
    let accessType: String
    let sources: [Source]
    let confirmed: [String]
    let unknowns: [String]
    let nextSteps: [String]
    let possibleOverlap: [String]
    let inRadius: Bool?
    let scores: Scores?
    let confidence: String
    let distanceMi: Double?
    let distanceNote: String?
    let score: ScoreResult?

    var categoryName: String {
        switch category {
        case 1: return "Verified"
        case 2: return "Strong evidence"
        case 3: return "Unconfirmed"
        default: return "Historical / unavailable"
        }
    }

    var isMarinOrOutside: Bool { inRadius == false }

    var distanceText: String {
        if let d = distanceMi { return String(format: "%.1f mi", d) }
        return distanceNote ?? "distance unknown"
    }

    var radiusText: String {
        switch inRadius {
        case .some(true): return "Inside 30 mi"
        case .some(false): return "Outside 30 mi"
        case .none: return "Radius unknown"
        }
    }
}
