import Foundation

// MARK: - Unified Line Diff Helper

public enum UnifiedDiffBuilder {
    public static func diff(before: String, after: String) -> [DiffLine] {
        let oldLines = before.components(separatedBy: .newlines)
        let newLines = after.components(separatedBy: .newlines)
        let difference = newLines.difference(from: oldLines)

        var removedIndices: Set<Int> = []
        var insertedByOffset: [Int: [String]] = [:]
        for change in difference {
            switch change {
            case .remove(let offset, _, _):
                removedIndices.insert(offset)
            case .insert(let offset, let element, _):
                insertedByOffset[offset, default: []].append(element)
            }
        }

        var output: [DiffLine] = []
        var emitted = 0
        for (idx, line) in oldLines.enumerated() where removedIndices.contains(idx) {
            emitted += 1
            output.append(DiffLine(id: "r-\(emitted)-\(idx)", kind: .removed, text: line))
        }
        for offset in insertedByOffset.keys.sorted() {
            for line in insertedByOffset[offset] ?? [] {
                emitted += 1
                output.append(DiffLine(id: "a-\(emitted)-\(offset)", kind: .added, text: line))
            }
        }
        return output
    }
}

// MARK: - XML / LSX / MXML Patcher

public enum XMLPatchStyle: Sendable {
    /// `<tag value="..." />` (RDR2 `system.xml`)
    case tagValueAttribute
    /// `<Attr name="..." value="..." />` (KCD I `attributes.xml`)
    case namedAttrElement(elementName: String, keyAttribute: String)
    /// `<attribute id="..." type="..." value="..." />` (BG3 `graphicSettings.lsx`)
    case lsxAttribute
    /// `<Property name="..." value="..." />` (No Man's Sky `TKGRAPHICSSETTINGS.MXML`)
    case mxmlProperty
}

public enum XMLPatcher {
    public static func validateXML(_ xml: String) throws {
        guard let data = xml.data(using: .utf8) else {
            throw FallacyError.invalidInput("XML text is not valid UTF-8.")
        }
        _ = try XMLDocument(data: data, options: [])
    }

    public static func patch(
        xml: String,
        updates: [String: String],
        style: XMLPatchStyle
    ) throws -> String {
        try validateXML(xml)
        var result = xml

        for key in updates.keys.sorted() {
            guard let newValue = updates[key] else { continue }
            let escapedKey = NSRegularExpression.escapedPattern(for: key)
            let pattern: String
            let replacement: String

            switch style {
            case .tagValueAttribute:
                pattern = "(<\(escapedKey)\\b[^>]*\\bvalue=\")([^\"]*)(\"[^>]*/>)"
                replacement = "$1\(escapeRegexReplacement(newValue))$3"
            case .namedAttrElement(let elem, let keyAttr):
                let eElem = NSRegularExpression.escapedPattern(for: elem)
                let eAttr = NSRegularExpression.escapedPattern(for: keyAttr)
                pattern = "(<\(eElem)\\b[^>]*\\b\(eAttr)=\"\(escapedKey)\"[^>]*\\bvalue=\")([^\"]*)(\"[^>]*/>)"
                replacement = "$1\(escapeRegexReplacement(newValue))$3"
            case .lsxAttribute:
                pattern = "(<attribute\\b[^>]*\\bid=\"\(escapedKey)\"[^>]*\\bvalue=\")([^\"]*)(\"[^>]*/>)"
                replacement = "$1\(escapeRegexReplacement(newValue))$3"
            case .mxmlProperty:
                pattern = "(<Property\\b[^>]*\\bname=\"\(escapedKey)\"[^>]*\\bvalue=\")([^\"]*)(\"[^>]*/>)"
                replacement = "$1\(escapeRegexReplacement(newValue))$3"
            }

            let regex = try NSRegularExpression(pattern: pattern, options: [])
            let nsRange = NSRange(result.startIndex..<result.endIndex, in: result)
            if regex.firstMatch(in: result, range: nsRange) != nil {
                result = regex.stringByReplacingMatches(in: result, range: nsRange, withTemplate: replacement)
            }
        }

        try validateXML(result)
        return result
    }

    private static func escapeRegexReplacement(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "$", with: "\\$")
    }
}

// MARK: - CryEngine CFG Patcher (user.cfg & custom .cfg)

public enum CryEngineCFGPatcher {
    public static func patch(cfg: String, updates: [String: String]) throws -> String {
        let lineEnding = cfg.contains("\r\n") ? "\r\n" : "\n"
        var lines = cfg.isEmpty ? [] : cfg.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var remaining = updates

        for i in lines.indices {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("--") || trimmed.hasPrefix("//") || trimmed.hasPrefix("#") || trimmed.hasPrefix(";") {
                continue
            }
            guard let eqIdx = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces)
            if let newVal = remaining.removeValue(forKey: key) {
                lines[i] = "\(key) = \(newVal)"
            }
        }

        if !remaining.isEmpty {
            if let last = lines.last, !last.isEmpty {
                // Keep existing trailing line intact before appending new CVars.
            } else if lines.last == "" {
                lines.removeLast()
            }
            for key in remaining.keys.sorted() {
                guard let val = remaining[key], !key.isEmpty else { continue }
                lines.append("\(key) = \(val)")
            }
        }

        var joined = lines.joined(separator: lineEnding)
        if !joined.hasSuffix(lineEnding) {
            joined += lineEnding
        }
        return joined
    }
}

// MARK: - JSON Patcher (Cyberpunk 2077 UserSettings.json + dotted key paths)

public enum JSONPatcher {
    /// Patches either Cyberpunk 2077 `data[].options[]` entries by option `name` OR top-level / dot-separated JSON keys.
    public static func patch(json: String, updates: [String: Any]) throws -> String {
        guard let data = json.data(using: .utf8) else {
            throw FallacyError.invalidInput("JSON text is not valid UTF-8.")
        }
        let parsed = try JSONSerialization.jsonObject(with: data, options: [])
        guard var root = parsed as? [String: Any] else {
            throw FallacyError.invalidInput("JSON root must be an object.")
        }

        var unmatched = updates

        // Cyberpunk 2077 UserSettings.json schema: { "data": [ { "group_name": "...", "options": [ { "name": "...", "value": ... } ] } ] }
        if var groups = root["data"] as? [[String: Any]] {
            for gIdx in groups.indices {
                if var options = groups[gIdx]["options"] as? [[String: Any]] {
                    for oIdx in options.indices {
                        if let name = options[oIdx]["name"] as? String,
                           let newValue = unmatched.removeValue(forKey: name) {
                            options[oIdx]["value"] = coerceJSONValue(newValue, matching: options[oIdx]["value"])
                        }
                    }
                    groups[gIdx]["options"] = options
                }
            }
            root["data"] = groups
        }

        // Standard top-level / dotted keys fallback
        for key in unmatched.keys.sorted() {
            guard let newValue = unmatched[key] else { continue }
            let parts = key.split(separator: ".").map(String.init)
            setNestedValue(&root, path: parts, value: newValue)
        }

        let outData = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        return String(decoding: outData, as: UTF8.self) + "\n"
    }

    private static func setNestedValue(_ dict: inout [String: Any], path: [String], value: Any) {
        guard let head = path.first else { return }
        if path.count == 1 {
            dict[head] = coerceJSONValue(value, matching: dict[head])
            return
        }
        var child = dict[head] as? [String: Any] ?? [:]
        setNestedValue(&child, path: Array(path.dropFirst()), value: value)
        dict[head] = child
    }

    private static func coerceJSONValue(_ value: Any, matching existing: Any?) -> Any {
        guard let str = value as? String else { return value }
        if existing is Bool || str == "true" || str == "false" {
            if str == "true" { return true }
            if str == "false" { return false }
        }
        if let existingNum = existing as? NSNumber {
            // Distinguish Bool bridged as NSNumber
            if CFGetTypeID(existingNum) == CFBooleanGetTypeID() {
                if str == "true" { return true }
                if str == "false" { return false }
            } else if let intVal = Int(str), !str.contains(".") {
                return intVal
            } else if let dblVal = Double(str) {
                return dblVal
            }
        }
        return str
    }
}

// MARK: - INI / cxbottle.conf Patcher

public enum INIPatcher {
    public static func patch(
        ini: String,
        section: String,
        updates: [String: String],
        quotedStyle: Bool = false
    ) -> String {
        let lineEnding = ini.contains("\r\n") ? "\r\n" : "\n"
        var lines = ini.isEmpty ? [] : ini.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }

        let targetHeader = "[\(section)]"
        var inTargetSection = false
        var sectionFound = false
        var insertIndex: Int?
        var remaining = updates

        for i in lines.indices {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                if inTargetSection {
                    insertIndex = i
                    inTargetSection = false
                }
                if trimmed.caseInsensitiveCompare(targetHeader) == .orderedSame {
                    inTargetSection = true
                    sectionFound = true
                }
                continue
            }
            guard inTargetSection, let eqIdx = trimmed.firstIndex(of: "=") else { continue }
            let rawKey = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let unquotedKey = rawKey.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if let newVal = remaining.removeValue(forKey: unquotedKey) {
                lines[i] = formatINILine(key: unquotedKey, value: newVal, quotedStyle: quotedStyle)
            }
        }

        if !remaining.isEmpty {
            let appended = remaining.keys.sorted().compactMap { key -> String? in
                guard let val = remaining[key] else { return nil }
                return formatINILine(key: key, value: val, quotedStyle: quotedStyle)
            }
            if sectionFound {
                let idx = insertIndex ?? lines.count
                lines.insert(contentsOf: appended, at: idx)
            } else {
                if !lines.isEmpty { lines.append("") }
                lines.append(targetHeader)
                lines.append(contentsOf: appended)
            }
        }

        return lines.joined(separator: lineEnding) + lineEnding
    }

    private static func formatINILine(key: String, value: String, quotedStyle: Bool) -> String {
        quotedStyle ? "\"\(key)\" = \"\(value)\"" : "\(key)=\(value)"
    }
}

// MARK: - Wine Plain-Text Registry (.reg) Patcher

public enum WineRegistryValue: Sendable, Equatable {
    case dword(UInt32)
    case string(String)

    public var rendered: String {
        switch self {
        case .dword(let v): String(format: "dword:%08x", v)
        case .string(let s): "\"\(s)\""
        }
    }
}

public enum WineRegistryPatcher {
    /// Safely updates/inserts keys under a Wine `.reg` section (e.g., `System\\CurrentControlSet\\Services\\winebus`).
    /// Preserves section timestamps (`[Section] 1735249852`) and all unrelated registry sections verbatim.
    public static func patch(
        reg: String,
        sectionPath: String,
        values: [String: WineRegistryValue]
    ) -> String {
        let lineEnding = reg.contains("\r\n") ? "\r\n" : "\n"
        var lines = reg.isEmpty ? [] : reg.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }

        let targetPrefix = "[\(sectionPath)]"
        var inTarget = false
        var sectionFound = false
        var insertIndex: Int?
        var remaining = values

        for i in lines.indices {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                if inTarget {
                    insertIndex = i
                    inTarget = false
                }
                if trimmed.lowercased().hasPrefix(targetPrefix.lowercased()) {
                    inTarget = true
                    sectionFound = true
                }
                continue
            }
            guard inTarget, trimmed.hasPrefix("\""), let eqIdx = trimmed.firstIndex(of: "=") else { continue }
            let rawKey = String(trimmed[..<eqIdx]).trimmingCharacters(in: .whitespaces)
            let unquotedKey = rawKey.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if let newVal = remaining.removeValue(forKey: unquotedKey) {
                lines[i] = "\"\(unquotedKey)\"=\(newVal.rendered)"
            }
        }

        if !remaining.isEmpty {
            let newLines = remaining.keys.sorted().compactMap { key -> String? in
                guard let val = remaining[key] else { return nil }
                return "\"\(key)\"=\(val.rendered)"
            }
            if sectionFound {
                var idx = insertIndex ?? lines.count
                // Insert before trailing blank lines of the section
                while idx > 0 && lines[idx - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                    idx -= 1
                }
                lines.insert(contentsOf: newLines, at: idx)
            } else {
                if !lines.isEmpty && !lines.last!.isEmpty { lines.append("") }
                lines.append("\(targetPrefix) \(Int(Date.now.timeIntervalSince1970))")
                lines.append(contentsOf: newLines)
            }
        }

        return lines.joined(separator: lineEnding) + lineEnding
    }
}
