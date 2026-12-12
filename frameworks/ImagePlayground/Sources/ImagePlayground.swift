// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
// ImagePlayground (macOS 15.1+): the members Apple's apps use (Keynote, Pages, Numbers Creator Studio).
// Image generation needs Apple Intelligence; Reef has none, so ImagePlaygroundViewController.isAvailable
// answers false, as it does on a Mac without Apple Intelligence (observed on the macOS 26.7 VM: false).
// Apps ask isAvailable (ObjC selector "available") before they offer the feature.
import AppKit

public struct ImagePlaygroundConcept {
    enum Kind { case text(String), extracted(String, String?), image(URL?) }
    let kind: Kind
    public static func text(_ text: String) -> ImagePlaygroundConcept { .init(kind: .text(text)) }
    public static func extracted(from text: String, title: String? = nil) -> ImagePlaygroundConcept {
        .init(kind: .extracted(text, title))
    }
    public static func image(_ url: URL) -> ImagePlaygroundConcept? { .init(kind: .image(url)) }
}

@MainActor
public class ImagePlaygroundViewController: NSViewController {
    @objc public var sourceImage: NSImage?
    @objc weak public var delegate: (any ImagePlaygroundViewController.Delegate)?
    public var concepts: [ImagePlaygroundConcept] = []

    @objc public convenience init() { self.init(nibName: nil, bundle: nil) }

    public override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 360)) }
    public override func viewDidLoad() { super.viewDidLoad() }
    public override func viewWillAppear() {
        super.viewWillAppear()
        // No generator: the sheet ends as a cancel, the path a delegate also sees when the user closes it.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.imagePlaygroundViewControllerDidCancel?(self)
        }
    }
    public override func viewDidDisappear() { super.viewDidDisappear() }
}

extension ImagePlaygroundViewController {
    @objc(available) public dynamic class var isAvailable: Bool { false }
}

extension ImagePlaygroundViewController {
    @objc(ImageGenerationViewControllerDelegate) public protocol Delegate: NSObjectProtocol {
        @objc @MainActor func imagePlaygroundViewController(_ imagePlaygroundViewController: ImagePlaygroundViewController, didCreateImageAt imageURL: URL)
        @MainActor @objc optional func imagePlaygroundViewControllerDidCancel(_ imagePlaygroundViewController: ImagePlaygroundViewController)
    }
}
