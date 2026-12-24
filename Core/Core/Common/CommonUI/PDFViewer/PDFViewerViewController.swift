//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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

import PDFKit
import UIKit

/// Shows a PDF with Apple's PDFKit. All PDFs in the app open here: files, module items, hand-ins and offline files.
///
/// It only shows. Zoom, text selection, the search bar and the reading by VoiceOver all come from `PDFView`.
/// The page number and the search button stand above the pages and not in the navigation bar, because the
/// grading screen has no place there, and its drawer covers the bottom. The screen around it shares the file.
final class PDFViewerViewController: UIViewController {
    let pdfView = PDFView()
    let pageLabel = UILabel()
    let searchButton = UIButton(type: .system)

    private let document: PDFDocument
    private let env: AppEnvironment
    private var fittedWidth: CGFloat = 0

    /// Gives nil if there is no PDF in the file, so that the caller can show it in another way.
    init?(url: URL, env: AppEnvironment) {
        guard let document = PDFDocument(url: url) else { return nil }
        self.document = document
        self.env = env
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest

        let bar = makeBar()
        let stack = UIStackView(arrangedSubviews: [bar, pdfView])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // The pages stay white, as on paper. Only the area around them follows light and dark mode.
        pdfView.backgroundColor = .backgroundMedium
        pdfView.accessibilityIdentifier = "PDFViewer.pdfView"
        pdfView.displayMode = .singlePageContinuous
        pdfView.isFindInteractionEnabled = true
        pdfView.delegate = self

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(updatePageLabel), name: .PDFViewPageChanged, object: pdfView)
        center.addObserver(self, selector: #selector(lockFormFields), name: .PDFViewVisiblePagesChanged, object: pdfView)
        center.addObserver(self, selector: #selector(updatePageLabel), name: .PDFViewDocumentChanged, object: pdfView)
        // A PDF with a password has no pages until the person writes the password.
        center.addObserver(self, selector: #selector(updatePageLabel), name: .PDFDocumentDidUnlock, object: document)

        pdfView.document = document
        updatePageLabel()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitWidth()
    }

    // MARK: - Private

    private func makeBar() -> UIView {
        pageLabel.font = .scaledNamedFont(.regular14)
        pageLabel.adjustsFontForContentSizeCategory = true
        pageLabel.textColor = .textDark
        pageLabel.accessibilityIdentifier = "PDFViewer.pageLabel"
        pageLabel.accessibilityTraits.insert(.updatesFrequently)

        searchButton.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        searchButton.accessibilityLabel = String(localized: "Search", bundle: .core)
        searchButton.accessibilityIdentifier = "PDFViewer.searchButton"
        searchButton.addAction(UIAction { [weak self] _ in self?.search() }, for: .primaryActionTriggered)

        let bar = UIStackView(arrangedSubviews: [pageLabel, searchButton])
        bar.alignment = .center
        bar.isLayoutMarginsRelativeArrangement = true
        bar.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 6)
        searchButton.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            searchButton.widthAnchor.constraint(equalToConstant: 44),
            searchButton.heightAnchor.constraint(equalToConstant: 44)
        ])
        return bar
    }

    private func search() {
        pdfView.becomeFirstResponder()
        pdfView.findInteraction.presentFindNavigator(showingReplace: false)
    }

    /// The page fills the width, and after a turn of the phone it does so again. A person who zoomed in keeps the zoom.
    private func fitWidth() {
        let width = pdfView.bounds.width
        let fit = pdfView.scaleFactorForSizeToFit
        guard width > 0, fit > 0, width != fittedWidth else { return }

        let isZoomedIn = fittedWidth > 0 && pdfView.scaleFactor > pdfView.minScaleFactor * 1.01
        fittedWidth = width
        pdfView.minScaleFactor = fit
        pdfView.maxScaleFactor = fit * 8
        if !isZoomedIn || pdfView.scaleFactor < fit {
            pdfView.scaleFactor = fit
        }
    }

    @objc private func updatePageLabel() {
        guard let page = pdfView.currentPage ?? document.page(at: 0) else {
            pageLabel.text = nil
            pageLabel.isAccessibilityElement = false
            return
        }
        let number = document.index(for: page) + 1
        pageLabel.text = "\(number) / \(document.pageCount)"
        pageLabel.isAccessibilityElement = true
        pageLabel.accessibilityLabel = String(localized: "Page", bundle: .core)
        pageLabel.accessibilityValue = String(localized: "\(number) of \(document.pageCount)", bundle: .core)
    }

    /// PDFKit lets a person write in the fields of a form, but nothing saves that text. So it must not look possible.
    @objc private func lockFormFields() {
        for page in pdfView.visiblePages {
            for annotation in page.annotations where annotation.type == "Widget" {
                annotation.isReadOnly = true
            }
        }
    }
}

extension PDFViewerViewController: PDFViewDelegate {
    /// Links go the same way as links in web pages, so that a link to the school opens in the app.
    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        env.router.route(to: url, from: self)
    }
}
