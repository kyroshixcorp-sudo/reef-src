// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

import AppIntents
import Foundation
import UniformTypeIdentifiers

// Default perform() of OpenIntent, absent from Reef's AppIntents.
extension OpenIntent {
    public func perform() async throws -> some IntentResult {
        return .result()
    }
}

// FileEntity / FileEntityIdentifier (macOS 15): absent from Reef's AppIntents; Keynote's document class has a
// FileEntityIdentifier-typed property, so creating a document called the NULL metadata accessor. Shapes from the
// macOS SDK's AppIntents.swiftinterface; named Reef* here (ALIAS_RENAME) because the SDK module declares them too.
// An identifier is a file URL or a draft identifier; its entity identifier string is the URL or "draft:<id>".
public struct ReefFileEntityIdentifier: Sendable, Hashable, Equatable, Codable {
    let url: URL?
    let draft: String?

    public static func file(url: URL) throws -> ReefFileEntityIdentifier { .init(url: url, draft: nil) }
    public static func draft(identifier: String) -> ReefFileEntityIdentifier { .init(url: nil, draft: identifier) }
    public var fileURL: URL? { get async throws { url } }
    public var draftIdentifier: String? { draft }
    public var isDraft: Bool { draft != nil }
}

extension ReefFileEntityIdentifier: EntityIdentifierConvertible {
    public static func entityIdentifier(for entityIdentifierString: String) -> ReefFileEntityIdentifier? {
        if entityIdentifierString.hasPrefix("draft:") {
            return .draft(identifier: String(entityIdentifierString.dropFirst(6)))
        }
        guard let url = URL(string: entityIdentifierString) else { return nil }
        return .init(url: url, draft: nil)
    }
    public var entityIdentifierString: String {
        if let draft { return "draft:" + draft }
        return url?.absoluteString ?? ""
    }
}

public protocol ReefFileEntity: AppEntity where Self.ID == ReefFileEntityIdentifier {
    static var supportedContentTypes: [UTType] { get }
}
