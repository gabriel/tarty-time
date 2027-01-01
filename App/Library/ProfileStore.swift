import AppCore
import Foundation
import FritzState

/// Device and folder choices belong to this Mac, not to a portable Tart image.
/// A clone or a new machine with the same name must opt into sharing again.
struct ProfileStore {
    private let db: StateDatabase
    private let home: String

    init(url: URL, library: Library) throws {
        home = library.home.resolvingSymlinksInPath().path
        db = try StateDatabase(url: url, migrations: [
            """
            CREATE TABLE profiles (
                home TEXT NOT NULL,
                directory TEXT NOT NULL,
                options BLOB NOT NULL,
                PRIMARY KEY (home, directory)
            );
            """
        ], schema: ["profiles": ["home", "directory", "options"]])
    }

    func load() throws -> [String: RunOptions] {
        let rows = try db.query("SELECT directory, options FROM profiles WHERE home = ?", [.text(home)])
        var profiles = [String: RunOptions]()
        for row in rows {
            guard let key = row["directory"]?.string, case .blob(let data) = row["options"] else { continue }
            profiles[key] = try JSONDecoder().decode(RunOptions.self, from: data)
        }
        return profiles
    }

    func save(_ options: RunOptions, for key: String) throws {
        try options.validate()
        if options == RunOptions() {
            try db.execute("DELETE FROM profiles WHERE home = ? AND directory = ?", [.text(home), .text(key)])
        } else {
            try db.execute(
                "INSERT OR REPLACE INTO profiles (home, directory, options) VALUES (?, ?, ?)",
                [.text(home), .text(key), .blob(try JSONEncoder().encode(options))]
            )
        }
    }
}
