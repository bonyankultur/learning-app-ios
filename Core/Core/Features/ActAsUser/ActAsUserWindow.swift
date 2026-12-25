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

import UIKit

/// A page with a bar or a button that stays at the bottom while the rest of the page scrolls.
public protocol FixedBottomBarPage: UIViewController {
    var fixedBottomBar: UIView? { get }
}

public class ActAsUserWindow: UIWindow {
    weak var loginDelegate: LoginDelegate?

    lazy var overlay = ActAsUserOverlay(frame: bounds, loginDelegate: loginDelegate)
    public var uiTestHelper: UIButton?

    #if TEST_MENU
    /// Only in the owner's test versions, see TestMenu.swift.
    public static var openTestMenu: (() -> Void)?

    override public func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        guard motion == .motionShake else { return super.motionEnded(motion, with: event) }
        Self.openTestMenu?()
    }
    #endif

    override public func layoutSubviews() {
        isActing = (
            !(rootViewController is LoadingViewController) &&
            !(rootViewController is LoginNavigationController) &&
            AppEnvironment.shared.currentSession?.actAsUserID != nil
        )

        super.layoutSubviews()

        if isPresentingSystemPicker { return }

        overlay.frame = bounds
        bringSubviewToFront(overlay)
        if let button = uiTestHelper {
            bringSubviewToFront(button)
        }
        overlay.setNeedsLayout()
    }

    public convenience init(frame: CGRect, loginDelegate: LoginDelegate) {
        self.init(frame: frame)
        self.loginDelegate = loginDelegate
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges()
    }

    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The window does not notice it when a page or a bar in it comes, goes or moves, so the page tells it.
    public static func fixedBottomBarDidChange() {
        guard let window = AppEnvironment.shared.window as? ActAsUserWindow, window.isActing else { return }
        window.overlay.setNeedsLayout()
    }

    /// What a page with its own fixed bar adds below its last row, so that the row can scroll free of the round button.
    /// All other pages get their room from the overlay. Here that would lift the bar too.
    public static var roomForButton: CGFloat {
        AppEnvironment.shared.currentSession?.actAsUserID == nil ? 0 : ActAsUserOverlay.roomForButton
    }

    var isActing = false {
        didSet {
            guard oldValue != isActing else { return }

            if overlay.superview == nil, isActing {
                addSubview(overlay)
            } else if !isActing {
                overlay.removeFromSuperview()
            }

            if isActing, let session = AppEnvironment.shared.currentSession {
                overlay.avatarView.name = session.userName
                overlay.avatarView.url = session.userAvatarURL
            }
        }
    }

    private var isPresentingSystemPicker: Bool {
        guard let topController = rootViewController?.topMostViewController()
        else { return false }

        if topController.isSystemAssetPicker {
            return true
        } else if let presentingController = topController.presentingViewController {
            return presentingController.isSystemAssetPicker
        } else {
            return false
        }
    }

    private func registerForTraitChanges() {
        let traits = [UITraitUserInterfaceStyle.self]
        registerForTraitChanges(traits) { (self: ActAsUserWindow, _) in
            NotificationCenter.default.post(
                name: .windowUserInterfaceStyleDidChange,
                object: nil,
                userInfo: ["style": self.traitCollection.userInterfaceStyle]
            )
        }
    }
}

class ActAsUserOverlay: UIView {
    private static let buttonSize: CGFloat = 48
    private static let gapAboveBar: CGFloat = 12
    private static let gapAboveButton: CGFloat = 8
    /// The button and its gap, and some air, because a bar can lie a little over the end of the scrolling part.
    static let roomForButton = gapAboveBar + buttonSize + 20

    weak var loginDelegate: LoginDelegate?
    private let pagesWithRoom = NSHashTable<UIViewController>.weakObjects()

    convenience init(frame: CGRect, loginDelegate: LoginDelegate?) {
        self.init(frame: frame)
        self.loginDelegate = loginDelegate

        backgroundColor = .clear
        layer.borderColor = UIColor.borderMasquerade.cgColor
        layer.borderWidth = 2
        addSubview(buttonContainer)
    }

    lazy var button: UIButton = {
        let button = UIButton(type: .custom)
        button.addTarget(self, action: #selector(stopActing), for: .primaryActionTriggered)
        button.accessibilityIdentifier = "ActAsUser.endActAsUserButton"
        button.accessibilityLabel = String(localized: "End Act as User", bundle: .core)
        return button
    }()

    lazy var avatarView = AvatarView()

    lazy var buttonContainer: UIView = {
        let container = UIView()
        container.backgroundColor = UIColor.backgroundLightest
        container.layer.borderColor = UIColor.borderMasquerade.cgColor
        container.layer.borderWidth = 4
        container.layer.cornerRadius = Self.buttonSize / 2
        container.frame = CGRect(x: bounds.width - 58, y: bounds.height - 58, width: Self.buttonSize, height: Self.buttonSize)

        avatarView.frame = CGRect(x: 6, y: 6, width: 36, height: 36)
        avatarView.hasBorder = false
        container.addSubview(avatarView)

        button.frame = container.bounds
        container.addSubview(button)

        return container
    }()

    private var topPage: UIViewController? {
        var top = window?.rootViewController
        // The page stays visible behind an alert, so the button must not jump down onto its bar.
        while let presented = top?.presentedViewController, !(presented is UIAlertController) {
            top = presented
        }
        return top
    }

    var tabBarController: UITabBarController? {
        topPage as? UITabBarController
    }

    private var topOfFixedBars: CGFloat? {
        topPage?.pagesOnScreen.compactMap { topOfFixedBar(on: $0) }.min()
    }

    private func topOfFixedBar(on page: UIViewController) -> CGFloat? {
        let navigation = page as? UINavigationController
        let toolbar: UIView? = navigation?.isToolbarHidden == false ? navigation?.toolbar : nil
        let fixedBar = (page as? FixedBottomBarPage)?.fixedBottomBar ?? toolbar
        guard let bar = fixedBar, bar.window != nil, !bar.isHidden, bar.alpha > 0, bar.bounds.height > 0 else { return nil }
        let top = bar.convert(bar.bounds, to: self).minY
        // A drawer can be open up to the title. Then no place is left above it, and the button stays at the bottom.
        let topOfPage = page.view.convert(page.view.bounds, to: self).minY + page.view.safeAreaInsets.top
        return top - Self.gapAboveBar - Self.buttonSize >= topOfPage ? top : nil
    }

    /// Moves the end of each page up by the place that the button takes, so that the last row can scroll free of it.
    private func makeRoom(for button: CGRect, above topOfFixedBars: CGFloat?) {
        let pages = (topPage?.pagesOnScreen ?? []).filter { !$0.isPartOfScrollingPage }
        for page in pages {
            // Only the innermost page gets room. A page can also get its inner page later, and then it gives its room back.
            guard !(page is FixedBottomBarPage), !pages.contains(where: { $0.parent === page }) else {
                if pagesWithRoom.contains(page) {
                    pagesWithRoom.remove(page)
                    page.additionalSafeAreaInsets.bottom = 0
                    setNeedsLayout()
                }
                continue
            }
            var room: CGFloat = 0
            let frame = page.view.convert(page.view.bounds, to: self)
            if frame.intersects(button), let outside = page.parent?.view ?? window {
                let safeEnd = outside.convert(outside.bounds, to: self).maxY - outside.safeAreaInsets.bottom
                room = max(0, min(frame.maxY, safeEnd, topOfFixedBars ?? .infinity) - button.minY + Self.gapAboveButton)
            }
            // Each change lays the page out again, and that comes back here.
            if abs(page.additionalSafeAreaInsets.bottom - room) > 0.5 {
                page.additionalSafeAreaInsets.bottom = room
                pagesWithRoom.add(page)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var bottomMargin: CGFloat = 10
        if let tabBarController = tabBarController {
            bottomMargin += tabBarController.tabBar.frame.height
        }
        var frame = buttonContainer.frame
        let previousY = frame.origin.y
        frame.origin.x = bounds.width - frame.width - 10
        frame.origin.y = bounds.height - frame.height - bottomMargin
        let topOfFixedBars = self.topOfFixedBars
        if let topOfFixedBars {
            frame.origin.y = min(frame.origin.y, topOfFixedBars - Self.gapAboveBar - frame.height)
        }
        if previousY != frame.origin.y {
            UIView.animate(withDuration: 0.25) {
                self.buttonContainer.frame = frame
            }
        } else {
            buttonContainer.frame = frame
        }
        makeRoom(for: frame, above: topOfFixedBars)
    }

    @objc func stopActing() {
        guard let viewController = window?.rootViewController?.topMostViewController() else { return }
        let session = AppEnvironment.shared.currentSession
        var message: String? = String(localized: "You will stop acting as this user and return to your account.", bundle: .core)
        if let name = session?.userName, session?.isFakeStudent != true {
            let template = String(localized: "You will stop acting as %@ and return to your account.", bundle: .core)
            message = String.localizedStringWithFormat(template, name)
        }
        var title = String(localized: "Stop acting as...", bundle: .core)
        if session?.isFakeStudent == true {
            title = String(localized: "Leave Student View", bundle: .core)
            message = String(localized: "Are you sure you want to exit Student View?", bundle: .core)
        }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        let ok = UIAlertAction(title: String(localized: "OK", bundle: .core), style: .default) { _ in
            if let loginDelegate = self.loginDelegate, let session = AppEnvironment.shared.currentSession {
                loginDelegate.stopActing(as: session)
            }
        }
        let cancelTitle = String(localized: "Cancel", bundle: .core)
        let cancel = UIAlertAction(title: cancelTitle, style: .cancel, handler: nil)
        alert.addAction(ok)
        alert.addAction(cancel)
        viewController.present(alert, animated: true)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if buttonContainer.frame.contains(point) {
            return button
        }
        return nil
    }
}

// MARK: - Overlay Exceptions

private extension UIViewController {

    var isSystemAssetPicker: Bool {
        switch self {
        case
            is UIDocumentPickerViewController,
            is UIImagePickerController:
            return true
        default:
            break
        }

        let typeName = String(describing: type(of: self))

        switch typeName {
        case
            "PUPhotoPickerHostViewController",
            "CAMImagePickerCameraViewController":
            return true
        default:
            break
        }

        return false
    }
}

private extension UIViewController {

    /// A page that stands in the rows of another page scrolls away with them, and needs no room of its own.
    var isPartOfScrollingPage: Bool {
        guard let parent else { return false }
        if parent.isPartOfScrollingPage { return true }
        // This one scrolls only from page to page.
        if parent is PagesViewController { return false }
        var outside = view.superview
        while let current = outside {
            if current is UIScrollView { return true }
            if current === parent.view { return false }
            outside = current.superview
        }
        return false
    }
}
