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

import Core
import SwiftUI

struct AttendanceScreen: View, ScreenViewTrackable {

    @StateObject private var viewModel: AttendanceViewModel
    @State private var isCalendarVisible = false
    @State private var isCallHomeVisible = false
    @Environment(\.appEnvironment) private var env
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let screenViewTrackingParameters: ScreenViewTrackingParameters

    init(context: Context, toolID: String) {
        _viewModel = StateObject(wrappedValue: AttendanceViewModel.page(of: .kept(context: context, toolID: toolID)))
        screenViewTrackingParameters = ScreenViewTrackingParameters(eventName: "/\(context.pathComponent)/attendance")
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.backgroundLightest)
            .navigationTitle(viewModel.className)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { groupMenu }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    calendarButton
                    if viewModel.hasCallHomeButton { callHomeButton }
                }
            }
            .snackBar(viewModel: viewModel.snackBarViewModel)
            .onAppear {
                viewModel.viewDidAppear()
                // On a phone the button for the rest of the students takes the place of the tab bar.
                if horizontalSizeClass == .compact { env.tabBar(isVisible: false) }
            }
            .onDisappear {
                viewModel.viewDidDisappear()
                env.tabBar(isVisible: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                viewModel.sendWaitingMarks()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                viewModel.didBecomeActive()
            }
    }

    @ViewBuilder
    private var content: some View {
        // Without the right to mark this group, there is nothing to wait for.
        if let firstLesson = viewModel.firstLesson, viewModel.state != .refused {
            BeforeFirstLessonView(firstLesson: firstLesson, today: viewModel.today, open: viewModel.openExtraLesson)
        } else {
            openDay
        }
    }

    @ViewBuilder
    private var openDay: some View {
        switch viewModel.state {
        case .loading:
            ProgressView()
                .progressViewStyle(.indeterminateCircle())
                .tellsWhenSlow()
        case .data:
            list
        case .empty:
            message(Text("There are no students in this group.", bundle: .teacher))
        case .refused:
            message(Text("You can not mark this group.", bundle: .teacher))
        case .failed:
            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(Color.textDanger)
                        .accessibilityHidden(true)
                    Text("Could not load", bundle: .teacher)
                        .font(.regular16)
                        .foregroundStyle(Color.textDarkest)
                }
                Button(action: viewModel.retry) {
                    Text("Load again", bundle: .teacher)
                        .padding(.horizontal, 40)
                }
                .buttonStyle(MainButtonStyle())
                .identifier("Attendance.retryButton")
            }
        }
    }

    private func message(_ text: Text) -> some View {
        text
            .font(.regular16)
            .foregroundStyle(Color.textDarkest)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
    }

    // MARK: - List

    private var list: some View {
        List(viewModel.rows) { row in
            AttendanceRowView(row: row)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.backgroundLightest)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable(action: viewModel.refresh)
        .disabled(viewModel.isMarkingRest)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            bottomText
                .font(.regular13)
                .multilineTextAlignment(.center)
            if viewModel.hasUnmarked || viewModel.isMarkingRest {
                Button(action: viewModel.markRestAsPresent) {
                    Text("Mark Remaining as Present", bundle: .teacher)
                        .opacity(viewModel.isMarkingRest ? 0 : 1)
                        .overlay {
                            if viewModel.isMarkingRest {
                                ProgressView().tint(Color(Brand.shared.buttonPrimaryText))
                            }
                        }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MainButtonStyle())
                .disabled(viewModel.isMarkingRest)
                .identifier("Attendance.markRestButton")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.backgroundLightest)
    }

    @ViewBuilder
    private var bottomText: some View {
        if let problem = viewModel.problem {
            Text(problem.line)
                .foregroundStyle(Color.textDanger)
        } else {
            Text("\(viewModel.markedCount) of \(viewModel.rows.count) marked", bundle: .teacher)
                .foregroundStyle(Color.textDark)
        }
    }

    // MARK: - Bar

    @ViewBuilder
    private var groupMenu: some View {
        if viewModel.groups.count > 1 {
            Menu {
                ForEach(viewModel.groups) { group in
                    Button {
                        viewModel.select(group)
                    } label: {
                        if group == viewModel.group {
                            Label(group.name, systemImage: "checkmark")
                        } else {
                            Text(group.name)
                        }
                    }
                }
            } label: {
                title(hasMenu: true)
            }
            .disabled(viewModel.isMarkingRest)
            .accessibilityHint(Text("Change group", bundle: .teacher))
            .identifier("Attendance.groupMenu")
        } else {
            title(hasMenu: false)
        }
    }

    private func title(hasMenu: Bool) -> some View {
        VStack(spacing: 1) {
            Text(viewModel.className)
                .font(.scaledRestrictly(.semibold16))
                .foregroundStyle(Color.textDarkest)
            if viewModel.subtitle.isNotEmpty {
                HStack(spacing: 4) {
                    Text(viewModel.subtitle)
                        .font(.scaledRestrictly(.regular14))
                    if hasMenu {
                        Image.chevronDown
                            .resizable()
                            .frame(width: 11, height: 11)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(Color.textDark)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var calendarButton: some View {
        Button {
            isCalendarVisible = true
        } label: {
            Image.calendarMonthLine
                .foregroundStyle(Color.textDarkest)
        }
        .disabled(viewModel.isMarkingRest)
        .accessibilityLabel(Text("Date picker", bundle: .teacher))
        .identifier("Attendance.selectDateButton")
        .popover(isPresented: $isCalendarVisible) {
            // With a very large text it can be higher than the screen.
            ViewThatFits(in: .vertical) {
                calendar
                ScrollView { calendar }
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    /// Always active, also when the list has not come: the sheet then shows the way to the reception.
    private var callHomeButton: some View {
        Button {
            isCallHomeVisible = true
        } label: {
            Image(systemName: "phone")
                .foregroundStyle(Color.textDarkest)
        }
        .accessibilityLabel(Text("Call Home", bundle: .teacher))
        .identifier("Attendance.callHomeButton")
        .sheet(isPresented: $isCallHomeVisible) { CallHomeScreen(viewModel: viewModel) }
        .onChange(of: isCallHomeVisible) { viewModel.isUnderSheet = isCallHomeVisible }
    }

    private var calendar: some View {
        VStack(spacing: 12) {
            AttendanceCalendar(
                chosenDay: viewModel.firstLesson == nil ? viewModel.chosenDay : nil,
                today: viewModel.today,
                activeDays: viewModel.activeDays
            ) {
                isCalendarVisible = false
                viewModel.select($0)
            }
            .tint(Color(Brand.shared.primary))
            if viewModel.offersExtraLesson {
                AUI.Divider()
                ExtraLessonRow(today: viewModel.today) {
                    isCalendarVisible = false
                    viewModel.openExtraLesson()
                }
                .padding(.horizontal, 8)
            }
        }
        .frame(width: AttendanceCalendar.width)
        .padding(12)
    }
}

struct MainButtonStyle: ButtonStyle {
    enum Kind {
        case main
        /// For the second way on a page.
        case pale
        /// Only text, for a way that few people need.
        case quiet
    }

    var kind = Kind.main
    var height: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.bold16)
            .foregroundStyle(Color(kind == .main ? Brand.shared.buttonPrimaryText : Brand.shared.linkColor))
            .frame(minHeight: height)
            .background(Color(Brand.shared.buttonPrimaryBackground).opacity(groundOpacity), in: Capsule())
            // A button without a ground can be pressed beside its words too.
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }

    private var groundOpacity: Double {
        switch kind {
        case .main: 1
        case .pale: 0.12
        case .quiet: 0
        }
    }
}
