//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

public class ListErrorView: UIView {
    @IBOutlet public weak var messageLabel: UILabel!
    @IBOutlet public weak var retryButton: UIButton!

    public override var isHidden: Bool {
        didSet {
            guard oldValue, !isHidden else { return }
            reportFailedPage()
        }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    public required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        commonInit()
    }

    func commonInit() {
        loadFromXib()
        retryButton.setTitle(String(localized: "Load Again", bundle: .core), for: .normal)
        retryButton.layer.borderColor = UIColor.borderDark.cgColor
    }
}

extension UIView {

    /// Tells the school that a person saw a page that could not load. The name of the page is the place.
    func reportFailedPage() {
        let page = sequence(first: self as UIResponder, next: \.next).first { $0 is UIViewController }
        SchoolTelemetry.seen(.screen, on: page)
    }
}
