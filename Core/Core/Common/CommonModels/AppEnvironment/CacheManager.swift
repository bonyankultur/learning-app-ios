//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as
// published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import CoreData
import Foundation

public class CacheManager {
    public private(set) static var lastDeletedAt: Int {
        get { return UserDefaults.standard.integer(forKey: "lastDeletedAt") }
        set { UserDefaults.standard.set(newValue, forKey: "lastDeletedAt") }
    }

    public static var bundleVersion: Int = {
        if let version = Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as? String, let v = Int(version) {
            return v
        }
        return 0
    }()

    // The reports of testers that are not sent yet. The name must not be in an app without the test menu.
    #if TEST_MENU
    private static let testerFolders = ["FaultReports"]
    #else
    private static let testerFolders: [String] = []
    #endif

    public static func resetAppIfNecessary() {
        // Before the first unlock of the phone, the settings look empty. Then each start would look like the first one of a new version.
        guard !UnsentWorkFolder.shared.isLocked else { return }
        let defaults = UserDefaults.standard

        guard defaults.bool(forKey: "reset_cache_on_next_launch") else {
            return clearIfNeeded()
        }

        for key in defaults.dictionaryRepresentation().keys where !defaults.objectIsForced(forKey: key) {
            defaults.removeObject(forKey: key)
        }

        clear()
        LoginSession.clearAll()
        // Without the logins, nobody can send it any more.
        UnsentWorkFolder.shared.removeAll(in: .shared)
        testerFolders.forEach { try? FileManager.default.removeItem(at: URL.Directories.library.appendingPathComponent($0)) }

        // Also clear documents, which we normally keep around
        clearDirectory(URL.Directories.documents)
    }

    public static func clearIfNeeded() {
        if lastDeletedAt != bundleVersion {
            clear()
        }
    }

    /// - parameters:
    ///   - moveDatabase: Older versions had the database of the unsent work in the caches, and this empties those. The app moves the
    ///     database when it opens it, and never after that: an open database loses its files with a move.
    public static func clear(moveDatabase: () -> Void = { _ = NSPersistentContainer.shared }) {
        moveDatabase()
        URLCache.shared.removeAllCachedResponses()
        clearAppGroup("group.com.instructure.Contexts") // LocalStoreAppGroupName
        clearCaches()
        clearLibrary()
        clearRNAsyncStorage()
        lastDeletedAt = bundleVersion
    }

    public static func clearAppGroup(_ id: String?) {
        guard let id = id, let folder = URL.Directories.sharedContainer(appGroup: id) else { return }
        clearDirectory(folder)
    }

    public static func clearCaches() {
        // The crash package keeps its waiting reports here. Each new version clears the caches at its first start,
        // and without this exception a crash of that first session is lost.
        // The database of the unsent work is only here if it could not move to its new place yet.
        clearDirectory(URL.Directories.caches(appGroup: nil), excludingPaths: ["io.sentry", "SentryCrash"] + UnsentWorkFolder.databaseParts)
        // Without an app group, the caches of the group are the same folder as above, and this would clear the reports too.
        guard let group = Bundle.main.appGroupID(), URL.Directories.sharedContainer(appGroup: group) != nil else { return }
        clearDirectory(URL.Directories.caches(appGroup: group))
    }

    public static func clearLibrary() {
        // The caches are inside this folder, and clearCaches() decides about them. The settings and the reports of testers that are not
        // sent yet stay too.
        clearDirectory(URL.Directories.library, excludingPaths: ["Caches", "Application Support", "Preferences"] + testerFolders)
        // What a person has not sent yet must live through an update.
        clearDirectory(URL.Directories.applicationSupport, excludingPaths: [UnsentWorkFolder.shared.root.lastPathComponent])
    }

    public static func clearRNAsyncStorage() {
        let asyncStorage = URL.Directories.documents.appendingPathComponent("RCTAsyncLocalStorage_V1")
        let manifestURL = asyncStorage.appendingPathComponent("manifest.json")
        let json = (try? Data(contentsOf: manifestURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        clearDirectory(asyncStorage)
        let preserve = [ "speed-grader-tutorial", "teacher.profile.developermenu" ]
        guard
            let previous = json,
            let manifest = try? JSONSerialization.data(withJSONObject: previous.filter({ entry in preserve.contains(entry.key) }))
        else { return }
        try? manifest.write(to: manifestURL, options: .atomic)
    }

    private static func clearDirectory(_ directory: URL, excludingPaths: [String]? = nil) {
        let fs = FileManager.default
        let urls = (try? fs.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in urls {
            if let excludingPaths, excludingPaths.contains(url.lastPathComponent) { continue }
            try? fs.removeItem(at: url)
        }
    }
}
