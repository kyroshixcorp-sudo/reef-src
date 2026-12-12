// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Text renderers (macOS 14/15: TextRenderer, Text.Layout, _TextRendererViewModifier, TextAttribute), which Reef's
// SwiftUI lacks; Keynote Creator Studio's views use them. Shapes from the SDK's SwiftUICore.swiftinterface (the
// frozen types keep their stored layout). Reef's text is drawn by its own Text: the renderer is kept but the text
// keeps its normal drawing, the layout handed to a renderer has no lines, and attributes are accepted and not shown.
// The nested types carry a Reef prefix here (Apple's name would be ambiguous with the SDK's own declaration); the
// wrapper exports them under Apple's names (ALIAS_RENAME in build.cfg).

import SwiftUI

public protocol TextAttribute: Hashable {}

public protocol TextRenderer: Animatable {
    func draw(layout: Text.ReefTextLayout, in ctx: inout GraphicsContext)
    @available(macOS 15.0, *)
    func sizeThatFits(proposal: ProposedViewSize, text: TextProxy) -> CGSize
    @available(macOS 15.0, *)
    var displayPadding: EdgeInsets { get }
}

@frozen public struct _TextRendererViewModifier<Renderer>: ViewModifier where Renderer: TextRenderer {
    @usableFromInline
    internal var renderer: Renderer

    public func body(content: Content) -> some View { content }
}

extension Text {
    public struct ReefTextLayout: RandomAccessCollection, Equatable {
        public var isTruncated: Bool { false }
        public var startIndex: Int { 0 }
        public var endIndex: Int { 0 }
        public subscript(index: Int) -> ReefTextLine { ReefTextLine() }

        public struct ReefTextLine: RandomAccessCollection, Equatable {
            public var origin: CGPoint = .zero
            public var startIndex: Int { 0 }
            public var endIndex: Int { 0 }
            public subscript(index: Int) -> ReefTextRun { ReefTextRun() }
            public var typographicBounds: ReefTypographicBounds { ReefTypographicBounds() }
        }

        public struct ReefTextRun: RandomAccessCollection, Equatable {
            public var startIndex: Int { 0 }
            public var endIndex: Int { 0 }
            public subscript(index: Int) -> ReefTextRunSlice { ReefTextRunSlice() }
            public subscript<T: TextAttribute>(_ type: T.Type) -> T? { nil }
            public var typographicBounds: ReefTypographicBounds { ReefTypographicBounds() }
        }

        public struct ReefTextRunSlice: Equatable {
            public var typographicBounds: ReefTypographicBounds { ReefTypographicBounds() }
        }

        @frozen public struct ReefTypographicBounds: Equatable, Sendable {
            public var origin: CGPoint
            public var width: CGFloat
            public var ascent: CGFloat
            public var descent: CGFloat
            public var leading: CGFloat
            public init() {
                origin = .zero
                (width, ascent, descent, leading) = (0, 0, 0, 0)
            }
        }

        @frozen public struct ReefDrawingOptions: OptionSet {
            public let rawValue: UInt32
            public init(rawValue: UInt32) { self.rawValue = rawValue }
        }
    }

    public func customAttribute<T>(_ value: T) -> Text where T: TextAttribute { self }
}

extension GraphicsContext {
    // A line of a renderer's layout: the layout Reef hands out has none.
    public func draw(_ line: Text.ReefTextLayout.ReefTextLine, options: Text.ReefTextLayout.ReefDrawingOptions = .init()) {}
}

@available(macOS 15.0, *)
extension TextProxy {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }
}
