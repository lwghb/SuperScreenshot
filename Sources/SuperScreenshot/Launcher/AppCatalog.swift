import AppKit

struct LaunchApplication: Codable {
    let url: URL
    let title: String
    let bundleID: String
    let names: [String]
    private let titleKey: String
    private enum CodingKeys: String, CodingKey { case url, title, bundleID, names }
    init(url: URL, title: String, bundleID: String, names: [String]) {
        self.url = url; self.title = title; self.bundleID = bundleID; self.names = names; self.titleKey = Self.key(title)
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(url: try values.decode(URL.self, forKey: .url), title: try values.decode(String.self, forKey: .title), bundleID: try values.decode(String.self, forKey: .bundleID), names: try values.decode([String].self, forKey: .names))
    }
    static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_CN")).filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
    }
    static func aliases(_ values: [String]) -> [String] {
        var result = values
        for value in Set(values) where !value.unicodeScalars.allSatisfy({ $0.isASCII }) {
            if let latin = value.applyingTransform(.toLatin, reverse: false)?.folding(options: .diacriticInsensitive, locale: nil) {
                result.append(latin)
                result.append(latin.split(whereSeparator: { $0.isWhitespace }).compactMap(\.first).map(String.init).joined())
            }
        }
        return Array(Set(result.map(key))).filter { !$0.isEmpty }
    }
    func score(_ text: String) -> Int? {
        score(normalized: Self.key(text))
    }
    func score(normalized query: String) -> Int? {
        guard !query.isEmpty else { return nil }
        if titleKey == query { return 0 }
        if names.contains(query) { return 1 }
        if names.contains(where: { $0.hasPrefix(query) }) { return 2 }
        if names.contains(where: { $0.contains(query) }) { return 3 }
        return nil
    }
}
enum AppCatalog {
    // A command-line helper has no declared UI localizations. Resolve against the
    // user's language preferences explicitly instead of its English Bundle fallback.
    static func displayTitle(bundle: Bundle, url: URL, table: [String: Any], languages: [String]) -> String {
        let available = Array(Set(bundle.localizations + table.keys.filter { $0 != "LocProvenance" }))
        let normalized = available.map { $0.replacingOccurrences(of: "_", with: "-") }
        let preferred = Bundle.preferredLocalizations(from: normalized, forPreferences: languages)
        func name(_ dictionary: [String: Any]) -> String? {
            for field in ["CFBundleDisplayName", "CFBundleName"] {
                if let value = dictionary[field] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return value }
            }
            return nil
        }
        for language in preferred {
            for original in available where original.replacingOccurrences(of: "_", with: "-") == language {
                if let title = name(table[original] as? [String: Any] ?? [:]) { return title }
                if let resource = bundle.resourceURL?.appendingPathComponent(original + ".lproj/InfoPlist.strings"),
                   let data = try? Data(contentsOf: resource),
                   let dictionary = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                   let title = name(dictionary) { return title }
            }
        }
        return name(bundle.localizedInfoDictionary ?? [:]) ?? FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    static func scan(roots: [URL]? = nil, onBatch: (([LaunchApplication]) -> Void)? = nil) -> [LaunchApplication] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let directories = roots ?? [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications"), URL(fileURLWithPath: "/System/Applications"), URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"), URL(fileURLWithPath: "/System/Library/CoreServices/Applications"), URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        var paths = Set<String>(), identifiers = Set<String>(), result: [LaunchApplication] = []
        func add(_ original: URL) {
            let resolved = ((try? URL(resolvingAliasFileAt: original, options: [.withoutUI, .withoutMounting])) ?? original).resolvingSymlinksInPath().standardizedFileURL
            guard resolved.pathExtension.lowercased() == "app", FileManager.default.fileExists(atPath: resolved.path), paths.insert(resolved.path).inserted, let bundle = Bundle(url: resolved) else { return }
            let info = bundle.infoDictionary ?? [:]
            let table: [String: Any]
            if let resource = bundle.resourceURL?.appendingPathComponent("InfoPlist.loctable"), let data = try? Data(contentsOf: resource), let value = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] { table = value } else { table = [:] }
            guard info["CFBundlePackageType"] as? String == "APPL" || info["CFBundleExecutable"] as? String != nil else { return }
            let identifier = bundle.bundleIdentifier ?? resolved.path
            guard identifiers.insert(identifier).inserted else { return }
            let fileName = resolved.deletingPathExtension().lastPathComponent
            let title = displayTitle(bundle: bundle, url: resolved, table: table, languages: UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages)
            var values = [fileName, title, identifier]
            for field in ["CFBundleDisplayName", "CFBundleName", "CFBundleExecutable"] { if let value = info[field] as? String { values.append(value) } }
            // Include Chinese localizations even when macOS currently uses English.
            for language in ["zh_CN", "zh-Hans", "zh-Hans_CN", "zh_TW", "zh-Hant", "en", "Base"] {
                if let url = bundle.url(forResource: "InfoPlist", withExtension: "strings", subdirectory: nil, localization: language), let data = try? Data(contentsOf: url), let dict = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] {
                    for field in ["CFBundleDisplayName", "CFBundleName"] { if let value = dict[field] as? String { values.append(value) } }
                }
            }
            if !table.isEmpty {
                for language in ["zh_CN", "zh-Hans", "zh-Hans_CN", "zh_TW", "zh-Hant", "en"] {
                    if let dict = table[language] as? [String: Any] {
                        for field in ["CFBundleDisplayName", "CFBundleName"] { if let value = dict[field] as? String { values.append(value) } }
                    }
                }
            }
            result.append(LaunchApplication(url: resolved, title: title, bundleID: identifier, names: LaunchApplication.aliases(values)))
            if result.count % 20 == 0 { onBatch?(result) }
        }
        // The active copy may be running from a build folder or Downloads.
        if roots == nil, Bundle.main.bundleURL.pathExtension == "app" { add(Bundle.main.bundleURL) }
        // Visit top-level apps first. Do not sort unrelated files in developer toolchains.
        let keys: Set<URLResourceKey> = [.isPackageKey, .isDirectoryKey, .isAliasFileKey, .isSymbolicLinkKey]
        var pending = directories
        var index = 0
        while index < pending.count {
            let directory = pending[index]
            index += 1
            if directory.pathExtension.lowercased() == "app" { add(directory); continue }
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
            ) else { continue }
            for url in entries {
                if url.pathExtension.lowercased() == "app" { add(url); continue }
                guard let flags = try? url.resourceValues(forKeys: keys) else { continue }
                if flags.isAliasFile == true || flags.isSymbolicLink == true { add(url) }
                else if flags.isDirectory == true && flags.isPackage != true { pending.append(url) }
            }
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

extension AppCatalog {
    static func matches(_ query: String, in apps: [LaunchApplication]) -> [LaunchApplication] {
        let key = LaunchApplication.key(query)
        guard !key.isEmpty else { return [] }
        var groups = [[LaunchApplication]](repeating: [], count: 4)
        for app in apps {
            if let rank = app.score(normalized: key) { groups[rank].append(app) }
        }
        return groups.flatMap { $0 }
    }
}
