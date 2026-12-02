import Foundation

/// Tiny wrapper so settings survive relaunches.
enum Prefs {
    static let d = UserDefaults.standard
    static func double(_ k: String, _ def: Double) -> Double { d.object(forKey: k) as? Double ?? def }
    static func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
    static func string(_ k: String) -> String? { d.string(forKey: k) }
    static func int(_ k: String) -> Int? { d.object(forKey: k) as? Int }
    static func set(_ v: Any?, _ k: String) { d.set(v, forKey: k) }
    static func raw<E: RawRepresentable>(_ k: String, _ def: E) -> E where E.RawValue == String {
        string(k).flatMap(E.init(rawValue:)) ?? def
    }
}
