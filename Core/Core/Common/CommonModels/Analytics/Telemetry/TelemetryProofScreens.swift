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

/// The proof that a replay never shows what a person types, a web page, a login page, a document or a picture.
///
/// Each kind of field has one invented fruit. The field says "SHUT <fruit>", and beside it a normal label says
/// "SEEN <fruit>" in the same size. scripts/telemetry-check/read-pictures/main.swift must find each SEEN and no SHUT in the
/// replay. So a covered field can not be mixed up with a picture that is too bad to read. The app also saves its own
/// pictures of the same screens without a cover, and in these the reader must find both.
enum TelemetryProofScreens {

    static let host = "test.school"

    private struct Step {
        var before: () -> Void = {}
        let screen: () -> UIViewController
        /// Two seconds later, when the screen stands still.
        var during: (UIViewController) -> Void = { _ in }
        /// The first keyboard stops a slow simulator for some seconds.
        var seconds: TimeInterval = 6
    }

    /// - Parameter firstError: Pictures are only sent after an error.
    static func show(from window: UIWindow?, firstError: @escaping () -> Void, then finish: @escaping () -> Void) {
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
        show(steps(firstError), on: root) {
            timer.invalidate()
            finish()
        }
    }

    private static func steps(_ firstError: @escaping () -> Void) -> [Step] {
        [
            // First the second lock: no pictures are made at all.
            Step(screen: { ProofLabelViewController("SHUT ONION") }),
            Step(before: { SchoolTelemetry.atSchool(URL(string: "https://real.school")) }, screen: { ProofLabelViewController("SHUT PEPPER") }),
            // Then the first lock: all kinds of fields, also with the keyboard, while pictures are made.
            Step(before: {
                SchoolTelemetry.proofTypesInPictures = true
                SchoolTelemetry.atSchool(URL(string: "https://\(host)"))
            }, screen: { ProofFieldsViewController() }, during: { screen in
                firstError()
                startTyping(in: screen)
            }, seconds: 12),
            Step(screen: { ProofAlertViewController() }),
            Step(screen: { UINavigationController(rootViewController: ProofTableViewController()) }, during: move),
            Step(screen: { UIHostingController(rootView: ProofSwiftUI()) }, during: { screen in
                move(screen)
                startTyping(in: screen)
            }),
            Step(screen: { UIHostingController(rootView: ProofList(fruit: "LIME").listStyle(.plain)) }, during: move),
            Step(screen: { UIHostingController(rootView: ProofList(fruit: "NUTMEG").listStyle(.insetGrouped)) }, during: move),
            Step(screen: { UIHostingController(rootView: ProofOwnParts()) }, during: startTyping(in:)),
            Step(screen: { ProofWebViewController() }, during: move, seconds: 10),
            Step(screen: { ProofPicturesViewController() }),
            // A person types: the pictures stop, and go on when the keyboard is away.
            Step(before: { SchoolTelemetry.proofTypesInPictures = false }, screen: { ProofTypingViewController() }, seconds: 12),
            Step(screen: { ProofLabelViewController("SEEN TURNIP") }),
            Step(screen: { ProofLoginViewController() })
        ]
    }

    private static func show(_ rest: [Step], on root: UIViewController, then finish: @escaping () -> Void) {
        guard let next = rest.first else { return finish() }
        next.before()
        let screen = next.screen()
        screen.modalPresentationStyle = .fullScreen
        root.present(screen, animated: true) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { next.during(screen) }
            DispatchQueue.main.asyncAfter(deadline: .now() + next.seconds) {
                writeCoveredViews(on: screen)
                screen.view.endEditing(true)
                root.dismiss(animated: true) { show(Array(rest.dropFirst()), on: root, then: finish) }
            }
        }
    }

    /// Which views are covered whole because of their name. If too little can be seen, the reason stands here.
    private static func writeCoveredViews(on screen: UIViewController) {
        guard let window = screen.view.window else { return }
        var lines = ["\(type(of: screen))"]
        func look(_ view: UIView) {
            let name = type(of: view).description()
            if TelemetryScrubber.coveredViews.contains(where: name.contains) || name.contains("DecorationView") {
                let place = view.convert(view.bounds, to: window)
                lines.append("  \(name) \(Int(place.minX)) \(Int(place.minY)) \(Int(place.width)) \(Int(place.height))")
            } else {
                view.subviews.forEach(look)
            }
        }
        look(window)
        // The package walks through the layers and not through the views, so a large one can come from there.
        func look(_ layer: CALayer) {
            let place = layer.convert(layer.bounds, to: window.layer)
            if place.width * place.height > 60_000 {
                let view = (layer.delegate as? UIView).map { type(of: $0).description() } ?? "no view"
                lines.append("  LAYER \(type(of: layer)) \(view) \(Int(place.minX)) \(Int(place.minY)) \(Int(place.width)) \(Int(place.height))")
            }
            (layer.sublayers ?? []).forEach(look)
        }
        if screen.presentedViewController is UIAlertController { look(window.layer) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("proof-screens/covered.txt")
        let before = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (before + lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private static func startTyping(in screen: UIViewController) {
        _ = screen.view.findAllSubviews(ofType: UITextField.self).first?.becomeFirstResponder()
    }

    /// The cover must also be at the right place while a list moves.
    private static func move(_ screen: UIViewController) {
        let lists = screen.view.findAllSubviews(ofType: UIScrollView.self).filter { !($0 is UITextView) }
        for turn in 0..<6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(turn) * 0.5) {
                lists.forEach { $0.setContentOffset(CGPoint(x: 0, y: turn.isMultiple(of: 2) ? 60 : 0), animated: true) }
            }
        }
    }

    static func label(_ words: String) -> UILabel {
        let label = UILabel()
        label.text = words
        label.font = font
        return label
    }

    static let font = UIFont.systemFont(ofSize: 24, weight: .semibold)

    static func picture(_ words: String) -> UIImage {
        let size = CGSize(width: 300, height: 90)
        return UIGraphicsImageRenderer(size: size).image { context in
            // Stripes, because a covered area gets the middle colour of what is under it, and that must not be red.
            for x in stride(from: 0, to: size.width, by: 20) {
                (Int(x) % 40 == 0 ? UIColor.red : .blue).setFill()
                context.fill(CGRect(x: x, y: 0, width: 20, height: size.height))
            }
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 20, width: size.width, height: 45))
            words.draw(at: CGPoint(x: 10, y: 26), withAttributes: [.font: font, .foregroundColor: UIColor.white])
        }
    }

    static func document(_ words: String) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 200)).pdfData { context in
            context.beginPage()
            words.draw(at: CGPoint(x: 20, y: 30), withAttributes: [.font: font])
            picture("").draw(at: CGPoint(x: 20, y: 90))
        }
    }

    static func page(_ content: String) -> String {
        """
        <html><meta name="viewport" content="width=device-width"><style>* { font: 600 24px sans-serif }</style>
        <body>\(content)<div style="height:900px;background:repeating-linear-gradient(90deg,#f00 0 20px,#00f 20px 40px)"></div></body></html>
        """
    }
}

/// Views from the top to the bottom, on a plain ground.
private class ProofStackViewController: UIViewController {
    let stack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        stack.axis = .vertical
        stack.spacing = 10
        view.addSubview(stack)
        stack.pin(inside: view, leading: 16, trailing: 16, top: 80, bottom: nil)
    }

    func add(_ fruit: String, _ view: UIView, height: CGFloat = 44) {
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        stack.addArrangedSubview(TelemetryProofScreens.label("SEEN \(fruit)"))
        stack.addArrangedSubview(view)
    }
}

private final class ProofLabelViewController: ProofStackViewController {
    private let words: String

    init(_ words: String) {
        self.words = words
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        stack.addArrangedSubview(TelemetryProofScreens.label(words))
    }
}

private final class ProofFieldsViewController: ProofStackViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let field = UITextField()
        field.text = "SHUT KIWI"
        field.font = TelemetryProofScreens.font
        add("KIWI", field)
        let text = UITextView()
        text.text = "SHUT LEMON"
        text.font = TelemetryProofScreens.font
        add("LEMON", text, height: 60)
        let search = UISearchBar()
        search.text = "SHUT MANGO"
        search.searchTextField.font = TelemetryProofScreens.font
        add("MANGO", search, height: 60)
    }
}

private final class ProofTableViewController: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "SEEN GRAPE"
        let search = UISearchController()
        search.searchBar.text = "SHUT GRAPE"
        search.searchBar.searchTextField.font = TelemetryProofScreens.font
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            let alert = UIAlertController(title: "SEEN PLUM", message: nil, preferredStyle: .alert)
            alert.addTextField {
                $0.text = "SHUT PLUM"
                $0.font = TelemetryProofScreens.font
            }
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 20 }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let field = UITextField()
        field.text = "SHUT BEAN"
        field.font = TelemetryProofScreens.font
        let row = UIStackView(arrangedSubviews: [TelemetryProofScreens.label("SEEN BEAN"), field])
        row.distribution = .fillEqually
        cell.contentView.addSubview(row)
        row.pin(inside: cell.contentView, leading: 16, trailing: 16, top: 8, bottom: 8)
        return cell
    }
}

/// On iOS 26 the package covers the whole screen under an alert. That is safe, and the report has the code of the error.
private final class ProofAlertViewController: ProofStackViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let alert = UIAlertController(title: "SEEN PEAR", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

private struct ProofRow<Field: View>: View {
    let fruit: String
    @ViewBuilder let field: (Binding<String>) -> Field
    @State private var typed: String

    init(_ fruit: String, @ViewBuilder field: @escaping (Binding<String>) -> Field) {
        self.fruit = fruit
        self.field = field
        self._typed = State(initialValue: "SHUT \(fruit)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "SEEN \(fruit)")
            field($typed)
        }
        .font(Font(TelemetryProofScreens.font))
    }
}

/// The fields of SwiftUI without a cover of our own, so only their type can cover them.
private struct ProofSwiftUI: View {
    @State private var searched = "SHUT OLIVE"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ProofRow("PEACH") { TextField("", text: $0) }
                    ProofRow("MELON") { TextField("", text: $0, axis: .vertical) }
                    ProofRow("CHERRY") { TextEditor(text: $0).frame(height: 50) }
                    ProofRow("POTATO") { _ in Image(uiImage: TelemetryProofScreens.picture("SHUT POTATO")) }
                    ForEach(0..<20, id: \.self) { _ in Text(verbatim: "SEEN OLIVE") }
                }
                .padding(16)
            }
            .navigationTitle(Text(verbatim: "SEEN OLIVE"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searched, placement: .navigationBarDrawer(displayMode: .always))
        }
    }
}

/// The package may cover a list of the system as a whole.
private struct ProofList: View {
    let fruit: String

    var body: some View {
        List(0..<20, id: \.self) { _ in
            ProofRow(fruit) { TextField("", text: $0) }
        }
    }
}

/// The parts of the app that hold a field.
private struct ProofOwnParts: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ProofRow("PAPAYA") { AUI.TextFieldCell(placeholder: "", text: $0) }
                ProofRow("BANANA") { AUI.TextEditorCell(text: $0) }
                ProofRow("COCONUT") { AUI.ScrollableTextEditor(text: $0, font: .semibold22) }
                ProofRow("APRICOT") { CustomTextField(placeholder: Text(verbatim: ""), text: $0, identifier: "", accessibilityLabel: Text(verbatim: "")) }
                ProofRow("LYCHEE") { SearchTextField(text: $0, prompt: "", onSubmit: {}) }
                ProofRow("QUINCE") { TextFieldRow(label: Text(verbatim: ""), placeholder: "", text: $0) }
            }
            .padding(16)
        }
    }
}

private final class ProofWebViewController: ProofStackViewController {
    private let editor = RichContentEditorViewController.create(env: .shared, context: .course("1"), uploadTo: .myFiles)

    override func viewDidLoad() {
        super.viewDidLoad()
        let web = CoreWebView()
        add("WALNUT", web, height: 150)
        web.loadHTMLString(TelemetryProofScreens.page("<p>SHUT WALNUT</p><input value='SHUT ALMOND'>"))
        addChild(editor)
        add("RAISIN", editor.view, height: 150)
        editor.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The editor loads its own empty page first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [editor] in
            editor.webView.loadHTMLString(TelemetryProofScreens.page("<div contenteditable>SHUT RAISIN</div>"))
        }
    }
}

private final class ProofPicturesViewController: ProofStackViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let document = PDFView()
        document.document = PDFDocument(data: TelemetryProofScreens.document("SHUT TOMATO"))
        document.autoScales = true
        add("TOMATO", document, height: 200)
        add("CARROT", UIImageView(image: TelemetryProofScreens.picture("SHUT CARROT")), height: 90)
    }
}

/// The label comes when the person already types, so it may be in no picture.
private final class ProofTypingViewController: ProofStackViewController {
    private let field = UITextField()

    override func viewDidLoad() {
        super.viewDidLoad()
        stack.addArrangedSubview(field)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        field.becomeFirstResponder()
        let label = TelemetryProofScreens.label("SHUT RADISH")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [stack] in
            stack.addArrangedSubview(label)
            // Counted from here, because the keyboard can stop the simulator before this.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { label.removeFromSuperview() }
        }
    }
}

/// The real login page of the app inside a plain screen. The label is outside of its cover, so only the stop can hide it.
private final class ProofLoginViewController: ProofStackViewController {
    private let login = LoginWebViewController.create(loginDelegate: nil, method: .normalLogin)

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(login)
        login.view.heightAnchor.constraint(equalToConstant: 300).isActive = true
        stack.addArrangedSubview(login.view)
        login.didMove(toParent: self)
        let label = TelemetryProofScreens.label("SHUT GARLIC")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [stack] in stack.addArrangedSubview(label) }
    }
}

#endif
