import Foundation

/// Turns a scan result into JSON, so scripts and other tools can read it.
/// This is what `--json` prints on the command line.
public enum JSONOutput {
    public static func data<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // Dates read the same in every time zone, and sort as text.
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(value)
    }

    public static func string<T: Encodable>(_ value: T) -> String? {
        data(value).map { String(decoding: $0, as: UTF8.self) }
    }
}
