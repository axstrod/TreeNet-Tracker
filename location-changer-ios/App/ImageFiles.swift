import Foundation

/// Apple's developer image, which holds the location simulation service. iOS drops it at every restart, so the
/// files stay on the phone after the first download.
enum ImageFiles {
    /// iOS 27 and later take the image in a different form.
    static var usesCryptex: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 }

    private static var name: String { usesCryptex ? "Xcode_iOS_DDI_Cryptex" : "Xcode_iOS_DDI_Personalized" }

    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
    }

    private static var files: [String] {
        let base = ["BuildManifest.plist", "Image.dmg", "Image.dmg.trustcache"]
        return usesCryptex ? base + ["Image.dmg.cryptex_info", "Image.dmg.root_hash"] : base
    }

    static var isSaved: Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    static func download() async throws {
        let source = URL(string: "https://raw.githubusercontent.com/doronz88/DeveloperDiskImage/main/PersonalizedImages/")!
            .appending(path: name)
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        // All or nothing, so a new manifest never ends up next to an old image.
        var fresh: [(URL, URL)] = []
        for file in files {
            let (temporary, response) = try await URLSession.shared.download(from: source.appending(path: file))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            fresh.append((temporary, folder.appending(path: file)))
        }
        for (temporary, destination) in fresh {
            try? manager.removeItem(at: destination)
            try manager.moveItem(at: temporary, to: destination)
        }
    }
}
