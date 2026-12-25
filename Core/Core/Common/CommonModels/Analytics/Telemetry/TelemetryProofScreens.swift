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

#if DEBUG

import PDFKit
import SwiftUI
import UIKit

/// Screens full of invented private texts and bright red pictures, for the proof that a replay shows none of them.
/// They have each kind of view that the app uses, and no server. scripts/telemetry-check/read-pictures/main.swift looks for
/// words and for this red in the replay, and in normal pictures of the same screens, to know that it can find them.
enum TelemetryProofScreens {

    static let words = "Anna Exempel homework 4711"

    static func show(from window: UIWindow?, then finish: @escaping () -> Void) {
        guard let window, let root = window.rootViewController else { return finish() }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("proof-screens")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var number = 0
        // The same screens without any cover, drawn as the replay draws them.
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            number += 1
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            try? image.pngData()?.write(to: folder.appendingPathComponent(String(format: "%03d.png", number)))
        }
        show(screens, on: root) {
            timer.invalidate()
            finish()
        }
    }

    private static let screens: [() -> UIViewController] = [
        { UIHostingController(rootView: ProofList()) },
        { UINavigationController(rootViewController: ProofTableViewController()) },
        { ProofWebViewController() },
        { ProofDocumentViewController() },
        { ProofTypingViewController() }
    ]

    private static func show(_ rest: [() -> UIViewController], on root: UIViewController, then finish: @escaping () -> Void) {
        guard let next = rest.first else { return finish() }
        let screen = next()
        screen.modalPresentationStyle = .fullScreen
        root.present(screen, animated: true) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                root.dismiss(animated: true) { show(Array(rest.dropFirst()), on: root, then: finish) }
            }
        }
    }

    static let picture: UIImage = {
        let size = CGSize(width: 300, height: 120)
        return UIGraphicsImageRenderer(size: size).image { context in
            // Stripes, because a covered area gets the middle colour of what is under it, and that must not be red.
            for x in stride(from: 0, to: size.width, by: 20) {
                (Int(x) % 40 == 0 ? UIColor.red : .blue).setFill()
                context.fill(CGRect(x: x, y: 0, width: 20, height: size.height))
            }
            words.draw(at: CGPoint(x: 10, y: 40), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 20), .foregroundColor: UIColor.white])
        }
    }()

    static let document: Data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600)).pdfData { context in
        context.beginPage()
        words.draw(at: CGPoint(x: 20, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
        picture.draw(at: CGPoint(x: 20, y: 160))
    }

    static let page = """
        <html><meta name="viewport" content="width=device-width"><body style="background:repeating-linear-gradient(90deg,#f00 0 20px,#00f 20px 40px);color:#fff;font:bold 28px sans-serif">
        <h1>\(words)</h1><p>\(words)</p><input value="\(words)"></body></html>
        """
}

private struct ProofList: View {
    @State private var typed = TelemetryProofScreens.words
    @State private var choice = 1

    var body: some View {
        NavigationStack {
            List {
                Section(TelemetryProofScreens.words) {
                    Text(TelemetryProofScreens.words)
                    Label(TelemetryProofScreens.words, systemImage: "star.fill")
                    Image(uiImage: TelemetryProofScreens.picture)
                    TextField("", text: $typed)
                    TextEditor(text: $typed)
                    Button(TelemetryProofScreens.words) {}
                    Text(TelemetryProofScreens.words).drawingGroup()
                    Picker("", selection: $choice) {
                        Text("Anna").tag(1)
                        Text("Exempel").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(TelemetryProofScreens.words)
            .toolbar { Button("Anna") {} }
        }
    }
}

private final class ProofTableViewController: UITableViewController {

    override func viewDidLoad() {
        super.viewDidLoad()
        title = TelemetryProofScreens.words
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Anna", style: .plain, target: nil, action: nil)
        let search = UISearchController()
        search.searchBar.text = TelemetryProofScreens.words
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        let choice = UISegmentedControl(items: ["Anna", "Exempel"])
        choice.selectedSegmentIndex = 0
        tableView.tableHeaderView = choice
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            let alert = UIAlertController(title: TelemetryProofScreens.words, message: TelemetryProofScreens.words, preferredStyle: .alert)
            alert.addTextField { $0.text = TelemetryProofScreens.words }
            alert.addAction(UIAlertAction(title: "Anna", style: .default))
            self?.present(alert, animated: true)
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 6 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { TelemetryProofScreens.words }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = TelemetryProofScreens.words
        cell.detailTextLabel?.text = TelemetryProofScreens.words
        cell.imageView?.image = TelemetryProofScreens.picture
        return cell
    }
}

private final class ProofWebViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let web = CoreWebView()
        view.addSubview(web)
        web.pin(inside: view)
        web.loadHTMLString(TelemetryProofScreens.page)
    }
}

private final class ProofDocumentViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let document = PDFView()
        document.document = PDFDocument(data: TelemetryProofScreens.document)
        document.autoScales = true
        view.addSubview(document)
        document.pin(inside: view)
    }
}

/// Texts and pictures without a list around them, and the keyboard.
private final class ProofTypingViewController: UIViewController {
    private let field = UITextField()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let label = UILabel()
        label.text = TelemetryProofScreens.words
        let text = UITextView()
        text.text = TelemetryProofScreens.words
        text.font = .systemFont(ofSize: 20)
        let button = UIButton(type: .system)
        button.setTitle(TelemetryProofScreens.words, for: .normal)
        field.text = TelemetryProofScreens.words
        let stack = UIStackView(arrangedSubviews: [label, field, UIImageView(image: TelemetryProofScreens.picture), button, text])
        stack.axis = .vertical
        stack.spacing = 12
        view.addSubview(stack)
        stack.pin(inside: view, leading: 16, trailing: 16, top: 100, bottom: 350)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
    }
}

#endif
