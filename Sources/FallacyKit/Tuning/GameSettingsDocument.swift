import Foundation

public enum GameSettingsFormat: String, Codable, Sendable, Equatable {
    case xml
    case lsx
    case mxml
    case json
    case ini
    case cfg
    case keyValues
    case wineRegistry
    case binary
    case encrypted
    case unknown
}

public enum GameSettingsValueKind: String, Codable, Sendable, Equatable {
    case boolean
    case integer
    case decimal
    case text
}

public struct GameSettingsEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    public let key: String
    public let value: String
    public let kind: GameSettingsValueKind
    public let commentHint: String?

    public init(key: String, value: String, kind: GameSettingsValueKind, commentHint: String? = nil) {
        self.key = key
        self.value = value
        self.kind = kind
        self.commentHint = commentHint
    }
}

public struct GameSettingsDocument: Sendable, Equatable {
    public let url: URL
    public let format: GameSettingsFormat
    public let originalText: String
    public let entries: [GameSettingsEntry]
    public let unavailableReason: String?

    public var isReadable: Bool {
        unavailableReason == nil && format != .binary && format != .encrypted && format != .unknown
    }

    public var valuesByKey: [String: String] {
        Dictionary(entries.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    public init(
        url: URL,
        format: GameSettingsFormat,
        originalText: String,
        entries: [GameSettingsEntry],
        unavailableReason: String? = nil
    ) {
        self.url = url
        self.format = format
        self.originalText = originalText
        self.entries = entries
        self.unavailableReason = unavailableReason
    }
}

public enum GameSettingsError: Error, LocalizedError, Sendable, Equatable {
    case unreadable(String)
    case binaryOrEncrypted(String)
    case unknownKey(String)
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let message), .binaryOrEncrypted(let message), .unknownKey(let message), .rejected(let message):
            message
        }
    }
}

/// Reads and patches recognized game settings files using the existing XML, CFG, JSON, INI, and Wine registry patchers.
public enum GameSettingsCodec {
    public static func load(from url: URL) throws -> GameSettingsDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw GameSettingsError.unreadable("Could not read \(url.lastPathComponent).")
        }
        return try load(data: data, url: url)
    }

    public static func load(data: Data, url: URL) throws -> GameSettingsDocument {
        if data.starts(with: [0x62, 0x70, 0x6C, 0x69, 0x73, 0x74]) { // bplist
            return GameSettingsDocument(
                url: url,
                format: .binary,
                originalText: "",
                entries: [],
                unavailableReason: "\(url.lastPathComponent) is a binary property list. Fallacy can only change readable text settings."
            )
        }
        if data.contains(0) {
            return GameSettingsDocument(
                url: url,
                format: .binary,
                originalText: "",
                entries: [],
                unavailableReason: "\(url.lastPathComponent) is binary. Fallacy can only change readable text settings."
            )
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return GameSettingsDocument(
                url: url,
                format: .encrypted,
                originalText: "",
                entries: [],
                unavailableReason: "\(url.lastPathComponent) is not readable text. It looks binary or encrypted, so Fallacy will not guess at the contents."
            )
        }
        if looksEncrypted(text: text, data: data) {
            return GameSettingsDocument(
                url: url,
                format: .encrypted,
                originalText: "",
                entries: [],
                unavailableReason: "\(url.lastPathComponent) looks encrypted. Fallacy can only change readable text settings."
            )
        }

        let format = detectFormat(url: url, text: text)
        switch format {
        case .binary, .encrypted, .unknown:
            return GameSettingsDocument(
                url: url,
                format: format,
                originalText: text,
                entries: [],
                unavailableReason: "\(url.lastPathComponent) is not a recognized text settings format."
            )
        case .xml, .lsx, .mxml:
            try XMLPatcher.validateXML(text)
            return GameSettingsDocument(url: url, format: format, originalText: text, entries: parseXML(text, format: format))
        case .json:
            return GameSettingsDocument(url: url, format: .json, originalText: text, entries: try parseJSON(text))
        case .ini:
            return GameSettingsDocument(url: url, format: .ini, originalText: text, entries: parseINI(text))
        case .cfg:
            return GameSettingsDocument(url: url, format: .cfg, originalText: text, entries: parseCFG(text))
        case .keyValues:
            return GameSettingsDocument(url: url, format: .keyValues, originalText: text, entries: parseKeyValues(text))
        case .wineRegistry:
            return GameSettingsDocument(url: url, format: .wineRegistry, originalText: text, entries: parseWineRegistry(text))
        }
    }

    public static func detectFormat(url: URL, text: String) -> GameSettingsFormat {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if ext == "reg" || trimmed.hasPrefix("WINE REGISTRY") || trimmed.hasPrefix("REGEDIT4") {
            return .wineRegistry
        }
        if ext == "json" || trimmed.hasPrefix("{") || trimmed.hasPrefix("[") && trimmed.contains("\"") && trimmed.contains(":") {
            if (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil {
                return .json
            }
        }
        if ext == "lsx" || text.contains("<attribute ") && text.contains("id=") {
            return .lsx
        }
        if ext == "mxml" || text.contains("<Property ") && text.contains("name=") {
            return .mxml
        }
        if ["xml", "lsx", "mxml"].contains(ext) || trimmed.hasPrefix("<?xml") || trimmed.hasPrefix("<") {
            return .xml
        }
        if looksLikeKeyValues(text) {
            return .keyValues
        }
        if ["ini", "conf"].contains(ext) || looksLikeINI(text) && text.contains("[") {
            return .ini
        }
        if ext == "cfg" || looksLikeCFG(text) {
            return .cfg
        }
        if ["ini", "conf"].contains(ext) || looksLikeINI(text) {
            return .ini
        }
        if looksLikeINI(text) || looksLikeCFG(text) {
            return .ini
        }
        _ = name
        return .unknown
    }

    public static func patch(document: GameSettingsDocument, updates: [String: String]) throws -> String {
        guard document.isReadable else {
            throw GameSettingsError.binaryOrEncrypted(document.unavailableReason ?? "This settings file is not readable text.")
        }
        let existing = Set(document.entries.map(\.key))
        for key in updates.keys where !existing.contains(key) {
            throw GameSettingsError.unknownKey("'\(key)' is not a setting in \(document.url.lastPathComponent). Fallacy only changes keys that already exist.")
        }
        guard !updates.isEmpty else { return document.originalText }

        switch document.format {
        case .lsx:
            return try XMLPatcher.patch(xml: document.originalText, updates: updates, style: .lsxAttribute)
        case .mxml:
            return try XMLPatcher.patch(xml: document.originalText, updates: updates, style: .mxmlProperty)
        case .xml:
            return try patchXML(document: document, updates: updates)
        case .json:
            return try JSONPatcher.patch(json: document.originalText, updates: updates)
        case .ini:
            return patchINI(text: document.originalText, updates: updates)
        case .cfg:
            return try CryEngineCFGPatcher.patch(cfg: document.originalText, updates: updates)
        case .keyValues:
            return patchKeyValues(text: document.originalText, updates: updates)
        case .wineRegistry:
            return patchWineRegistry(text: document.originalText, document: document, updates: updates)
        case .binary, .encrypted, .unknown:
            throw GameSettingsError.binaryOrEncrypted(document.unavailableReason ?? "This settings file is not readable text.")
        }
    }

    public static func kind(of value: String) -> GameSettingsValueKind {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if ["true", "false", "yes", "no", "on", "off"].contains(lowered) {
            return .boolean
        }
        if Int(trimmed) != nil {
            return .integer
        }
        if Double(trimmed) != nil {
            return .decimal
        }
        return .text
    }

    // MARK: - Detection helpers

    private static func looksEncrypted(text: String, data: Data) -> Bool {
        if text.contains("-----BEGIN") { return true }
        let scalars = text.unicodeScalars
        guard !scalars.isEmpty else { return false }
        let controlCount = scalars.filter { $0.value < 9 || ($0.value > 13 && $0.value < 32) }.count
        return Double(controlCount) / Double(scalars.count) > 0.08 && data.count > 32
    }

    private static func looksLikeKeyValues(_ text: String) -> Bool {
        let pattern = #""[^"]+"\s+"[^"]*""#
        return text.range(of: pattern, options: .regularExpression) != nil && text.contains("{")
    }

    private static func looksLikeCFG(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("--"), !trimmed.hasPrefix("//"), !trimmed.hasPrefix("#") else { return false }
            return trimmed.contains("=") && !trimmed.contains(" = \"") && !trimmed.hasPrefix("[")
        }
    }

    private static func looksLikeINI(_ text: String) -> Bool {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let hasSection = lines.contains { $0.hasPrefix("[") && $0.hasSuffix("]") }
        let hasAssignment = lines.contains { $0.contains("=") && !$0.hasPrefix("//") && !$0.hasPrefix("#") && !$0.hasPrefix(";") }
        return hasAssignment && (hasSection || lines.contains { $0.contains(" = ") || $0.contains("=") })
    }

    // MARK: - Parsers

    private static func parseXML(_ xml: String, format: GameSettingsFormat) -> [GameSettingsEntry] {
        var entries: [GameSettingsEntry] = []
        var seen: Set<String> = []

        func add(_ key: String, _ value: String) {
            guard !key.isEmpty, seen.insert(key).inserted else { return }
            entries.append(GameSettingsEntry(key: key, value: value, kind: kind(of: value)))
        }

        switch format {
        case .lsx:
            for match in matches(pattern: #"<attribute\b[^>]*\bid="([^"]+)"[^>]*\bvalue="([^"]*)""#, in: xml) {
                add(match[1], match[2])
            }
        case .mxml:
            for match in matches(pattern: #"<Property\b[^>]*\bname="([^"]+)"[^>]*\bvalue="([^"]*)""#, in: xml) {
                add(match[1], match[2])
            }
        default:
            for match in matches(pattern: #"<([A-Za-z_][\w:.-]*)\b([^>]*)/?>"#, in: xml) {
                let element = match[1]
                let attrs = match[2]
                let named = matches(pattern: #"\bname="([^"]+)""#, in: attrs).first?[1]
                let value = matches(pattern: #"\bvalue="([^"]*)""#, in: attrs).first?[1]
                if let named, let value {
                    add(named, value)
                } else if let value {
                    add(element, value)
                }
                for attr in matches(pattern: #"\b([A-Za-z_][\w:.-]*)="([^"]*)""#, in: attrs) {
                    let name = attr[1]
                    if ["value", "id", "type", "name", "template"].contains(name) { continue }
                    add("\(element).\(name)", attr[2])
                    add(name, attr[2])
                }
            }
        }
        return entries
    }

    private static func parseJSON(_ json: String) throws -> [GameSettingsEntry] {
        let parsed = try JSONSerialization.jsonObject(with: Data(json.utf8))
        guard let root = parsed as? [String: Any] else {
            throw GameSettingsError.unreadable("JSON settings root must be an object.")
        }
        var entries: [GameSettingsEntry] = []

        if let groups = root["data"] as? [[String: Any]] {
            for group in groups {
                guard let options = group["options"] as? [[String: Any]] else { continue }
                for option in options {
                    guard let name = option["name"] as? String else { continue }
                    let value = stringifyJSON(option["value"])
                    entries.append(GameSettingsEntry(key: name, value: value, kind: kind(of: value)))
                }
            }
        }

        flattenJSON(root, prefix: "", into: &entries)
        var seen: Set<String> = []
        return entries.filter { seen.insert($0.key).inserted }
    }

    private static func flattenJSON(_ value: Any, prefix: String, into entries: inout [GameSettingsEntry]) {
        if let dict = value as? [String: Any] {
            if prefix == "data" { return }
            for key in dict.keys.sorted() {
                let next = prefix.isEmpty ? key : "\(prefix).\(key)"
                flattenJSON(dict[key] as Any, prefix: next, into: &entries)
            }
            return
        }
        if value is [Any] { return }
        guard !prefix.isEmpty else { return }
        let rendered = stringifyJSON(value)
        entries.append(GameSettingsEntry(key: prefix, value: rendered, kind: kind(of: rendered)))
    }

    private static func stringifyJSON(_ value: Any?) -> String {
        guard let value else { return "" }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if let bool = value as? Bool {
            return bool ? "true" : "false"
        }
        if let string = value as? String {
            return string
        }
        return String(describing: value)
    }

    private static func parseINI(_ text: String) -> [GameSettingsEntry] {
        var section = ""
        var entries: [GameSettingsEntry] = []
        var counts: [String: Int] = [:]
        var pendingComment: String?

        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("#") || trimmed.hasPrefix(";") {
                pendingComment = trimmed
                continue
            }
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                section = String(trimmed.dropFirst().dropLast())
                pendingComment = nil
                continue
            }
            guard let parsed = splitAssignment(trimmed) else {
                pendingComment = nil
                continue
            }
            counts[parsed.key, default: 0] += 1
            let hint = [pendingComment, parsed.trailingComment]
                .compactMap { $0 }
                .joined(separator: " ")
            entries.append(GameSettingsEntry(
                key: parsed.key,
                value: parsed.value,
                kind: kind(of: parsed.value),
                commentHint: hint.isEmpty ? nil : hint
            ))
            if !section.isEmpty {
                entries.append(GameSettingsEntry(
                    key: "\(section).\(parsed.key)",
                    value: parsed.value,
                    kind: kind(of: parsed.value),
                    commentHint: hint.isEmpty ? nil : hint
                ))
            }
            pendingComment = nil
        }
        return uniqued(entries)
    }

    private static func parseCFG(_ text: String) -> [GameSettingsEntry] {
        var entries: [GameSettingsEntry] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("--") || trimmed.hasPrefix("//") || trimmed.hasPrefix("#") || trimmed.hasPrefix(";") {
                continue
            }
            guard let parsed = splitAssignment(trimmed) else { continue }
            entries.append(GameSettingsEntry(
                key: parsed.key,
                value: parsed.value,
                kind: kind(of: parsed.value),
                commentHint: parsed.trailingComment
            ))
        }
        return uniqued(entries)
    }

    private static func parseKeyValues(_ text: String) -> [GameSettingsEntry] {
        uniqued(matches(pattern: #""([^"]+)"\s+"([^"]*)""#, in: text).map { match in
            GameSettingsEntry(key: match[1], value: match[2], kind: kind(of: match[2]))
        })
    }

    private static func parseWineRegistry(_ text: String) -> [GameSettingsEntry] {
        var section = ""
        var entries: [GameSettingsEntry] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                let body = trimmed.dropFirst()
                section = String(body.prefix { $0 != "]" })
                continue
            }
            guard trimmed.hasPrefix("\""), let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            var value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("dword:") {
                let hex = String(value.dropFirst(6))
                if let parsed = UInt32(hex, radix: 16) {
                    value = String(parsed)
                }
            } else {
                value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
            let qualified = section.isEmpty ? key : "\(section)|\(key)"
            entries.append(GameSettingsEntry(key: qualified, value: value, kind: kind(of: value)))
            entries.append(GameSettingsEntry(key: key, value: value, kind: kind(of: value)))
        }
        return uniqued(entries)
    }

    private static func uniqued(_ entries: [GameSettingsEntry]) -> [GameSettingsEntry] {
        var seen: Set<String> = []
        return entries.filter { seen.insert($0.key).inserted }
    }

    private static func splitAssignment(_ line: String) -> (key: String, value: String, trailingComment: String?)? {
        guard let eq = line.firstIndex(of: "=") else { return nil }
        let key = line[..<eq].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        guard !key.isEmpty else { return nil }
        var rest = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
        var comment: String?
        if let commentRange = rest.range(of: " //") ?? rest.range(of: " #") ?? rest.range(of: " ;") {
            comment = String(rest[commentRange.lowerBound...]).trimmingCharacters(in: .whitespaces)
            rest = String(rest[..<commentRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        if rest.hasPrefix("\""), rest.hasSuffix("\""), rest.count >= 2 {
            rest = String(rest.dropFirst().dropLast())
        }
        return (key, rest, comment)
    }

    // MARK: - Patch helpers

    private static func patchXML(document: GameSettingsDocument, updates: [String: String]) throws -> String {
        let namedSettings = namedAttributeSettings(in: document.originalText)
        let tagValueKeys = Set(matches(pattern: #"<([A-Za-z_][\w:.-]*)\b[^>]*\bvalue=""#, in: document.originalText).map { $0[1] })
            .subtracting(Set(namedSettings.values.map(\.element)))
        var tagUpdates: [String: String] = [:]
        var namedUpdates: [String: [String: String]] = [:]
        var attributeUpdates: [String: String] = [:]
        for (key, value) in updates {
            if let named = namedSettings[key] {
                namedUpdates["\(named.element)\u{1f}\(named.keyAttr)", default: [:]][key] = value
            } else if tagValueKeys.contains(key) {
                tagUpdates[key] = value
            } else {
                attributeUpdates[key] = value
            }
        }
        var result = document.originalText
        if !tagUpdates.isEmpty {
            result = try XMLPatcher.patch(xml: result, updates: tagUpdates, style: .tagValueAttribute)
        }
        for (group, groupUpdates) in namedUpdates {
            let parts = group.split(separator: "\u{1f}", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            result = try XMLPatcher.patch(
                xml: result,
                updates: groupUpdates,
                style: .namedAttrElement(elementName: parts[0], keyAttribute: parts[1])
            )
        }
        if !attributeUpdates.isEmpty {
            result = try patchXMLAttributes(xml: result, updates: attributeUpdates)
        }
        try XMLPatcher.validateXML(result)
        return result
    }

    private static func namedAttributeSettings(in xml: String) -> [String: (element: String, keyAttr: String)] {
        var map: [String: (element: String, keyAttr: String)] = [:]
        for match in matches(pattern: #"<([A-Za-z_][\w:.-]*)\b([^>]*)/?>"#, in: xml) {
            let attrs = match[2]
            guard let name = matches(pattern: #"\bname="([^"]+)""#, in: attrs).first?[1],
                  matches(pattern: #"\bvalue=""#, in: attrs).isEmpty == false else { continue }
            if map[name] == nil {
                map[name] = (match[1], "name")
            }
        }
        return map
    }

    private static func patchXMLAttributes(xml: String, updates: [String: String]) throws -> String {
        var result = xml
        for key in updates.keys.sorted() {
            guard let newValue = updates[key] else { continue }
            let attrName: String
            let elementName: String?
            if let dot = key.firstIndex(of: ".") {
                elementName = String(key[..<dot])
                attrName = String(key[key.index(after: dot)...])
            } else {
                elementName = nil
                attrName = key
            }
            let escapedAttr = NSRegularExpression.escapedPattern(for: attrName)
            let pattern: String
            if let elementName {
                let escapedElement = NSRegularExpression.escapedPattern(for: elementName)
                pattern = "(<\(escapedElement)\\b[^>]*\\b\(escapedAttr)=\")([^\"]*)(\")"
            } else {
                pattern = "(\\b\(escapedAttr)=\")([^\"]*)(\")"
            }
            let regex = try NSRegularExpression(pattern: pattern)
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            let matchesFound = regex.matches(in: result, range: range)
            if matchesFound.isEmpty {
                throw GameSettingsError.unknownKey("'\(key)' is not a setting in this XML file.")
            }
            if elementName == nil && matchesFound.count > 1 {
                throw GameSettingsError.rejected("'\(key)' appears more than once. Use the Element.key form.")
            }
            let replacement = "$1\(escapeRegexReplacement(newValue))$3"
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
        }
        return result
    }

    private static func patchINI(text: String, updates: [String: String]) -> String {
        let lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        var remaining = updates
        var section = ""
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                section = String(trimmed.dropFirst().dropLast())
                return line
            }
            guard let parsed = splitAssignment(trimmed) else { return line }
            let qualified = section.isEmpty ? parsed.key : "\(section).\(parsed.key)"
            let newValue = remaining.removeValue(forKey: parsed.key) ?? remaining.removeValue(forKey: qualified)
            guard let newValue else { return line }
            return replaceINIValue(in: line, with: newValue)
        }
        var joined = lines.joined(separator: lineEnding)
        if text.hasSuffix(lineEnding), !joined.hasSuffix(lineEnding) {
            joined += lineEnding
        }
        return joined
    }

    private static func replaceINIValue(in line: String, with newValue: String) -> String {
        guard let eq = line.firstIndex(of: "=") else { return line }
        let prefix = String(line[...eq])
        var rest = String(line[line.index(after: eq)...])
        let leading = rest.prefix { $0 == " " || $0 == "\t" }
        rest = String(rest.dropFirst(leading.count))
        let quoted = rest.hasPrefix("\"")
        var comment = ""
        if let commentRange = rest.range(of: " //") ?? rest.range(of: " #") ?? rest.range(of: " ;") {
            comment = String(rest[commentRange.lowerBound...])
        }
        let rendered = quoted ? "\"\(newValue)\"" : newValue
        let spacer = String(leading)
        return prefix + spacer + rendered + comment
    }

    private static func patchKeyValues(text: String, updates: [String: String]) -> String {
        var result = text
        for key in updates.keys.sorted() {
            guard let newValue = updates[key] else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: key)
            let pattern = "(\"\(escaped)\"\\s+\")([^\"]*)(\")"
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            if let first = regex.firstMatch(in: result, range: range) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: first.range,
                    withTemplate: "$1\(escapeRegexReplacement(newValue))$3"
                )
            }
        }
        return result
    }

    private static func patchWineRegistry(text: String, document: GameSettingsDocument, updates: [String: String]) -> String {
        var result = text
        var grouped: [String: [String: WineRegistryValue]] = [:]
        for (key, value) in updates {
            let section: String
            let bare: String
            let split = key.split(separator: "|", maxSplits: 1).map(String.init)
            if split.count == 2 {
                section = split[0]
                bare = split[1]
            } else if let entry = document.entries.first(where: { $0.key.hasSuffix("|\(key)") }) {
                let parts = entry.key.split(separator: "|", maxSplits: 1).map(String.init)
                section = parts[0]
                bare = key
            } else {
                continue
            }
            let current = document.valuesByKey[key] ?? document.valuesByKey[bare] ?? ""
            let rendered: WineRegistryValue
            if let intVal = UInt32(value) ?? UInt32(value.replacingOccurrences(of: "dword:", with: ""), radix: 16),
               GameSettingsCodec.kind(of: current) == .integer || current.allSatisfy(\.isNumber) {
                rendered = .dword(intVal)
            } else {
                rendered = .string(value)
            }
            grouped[section, default: [:]][bare] = rendered
        }
        for (section, values) in grouped {
            result = WineRegistryPatcher.patch(reg: result, sectionPath: section, values: values)
        }
        return result
    }

    private static func matches(pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).map { match in
            (0..<match.numberOfRanges).compactMap { idx in
                guard let range = Range(match.range(at: idx), in: text) else { return nil }
                return String(text[range])
            }
        }
    }

    private static func escapeRegexReplacement(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "$", with: "\\$")
    }
}
