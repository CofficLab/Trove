import Foundation

enum TroveL10n {
    static func t(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module)
    }

    static func t(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
        String(format: String(localized: key, bundle: .module), arguments: arguments)
    }
}

@MainActor
enum TroveFormat {
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static func size(_ bytes: Int64) -> String {
        byteFormatter.string(fromByteCount: bytes)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        return dateFormatter.string(from: date)
    }
}
