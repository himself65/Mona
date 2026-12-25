import Foundation

// Use the source tables directly so this runs without an installed app or a GUI.
func strings(_ language: String, _ table: String) throws -> [String: String] {
    let url = URL(fileURLWithPath: "Resources/\(language).lproj/\(table).strings")
    return try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: url))
}

func placeholders(_ text: String) -> [String] {
    let pattern = try! NSRegularExpression(pattern: #"%(@|ld|\.\df|%)"#)
    return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        .map { (text as NSString).substring(with: $0.range) }
}

for table in ["Localizable", "InfoPlist"] {
    let english = try strings("en", table)
    let translated = try strings("zh-Hans", table)
    precondition(!english.isEmpty && english.keys == translated.keys, "Missing keys in \(table)")
    for (key, value) in english {
        let localized = translated[key]!
        precondition(!localized.isEmpty && !value.isEmpty, "Empty string for \(key)")
        precondition(placeholders(value) == placeholders(localized), "Format mismatch for \(key)")
        if table == "Localizable" {
            precondition(key == value, "English fallback mismatch for \(key)")
        }
    }
    print("PASS \(english.count) \(table) keys and format placeholders")
}
