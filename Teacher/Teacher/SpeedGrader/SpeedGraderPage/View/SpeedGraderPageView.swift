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

import Core
import SwiftUI
import Combine

/// A SpeedGrader page representing a student's submission.
/// It doesn't have a navigaton bar (it's parent `SpeedGraderScreen` handles it),
/// but has it's own header, split layout, drawer, etc.
/// - Note: Users navigate between SpeedGrader pages via horizontal swipes.
/// Make sure subviews don't interfere with this gesture.
struct SpeedGraderPageView: View {

    private enum Layout {
        case portrait
        case landscape // only on iPads no matter the iPhone screen size
    }

    @Environment(\.viewController) private var controller
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The index used for paging
    let userIndexInSubmissionList: Int

    // MARK: - Tab & Drawer properties

    @State private var drawerState: DrawerState
    @State private var selectedTab: SpeedGraderPageTab = .grades
    @AccessibilityFocusState private var a11yFocusedTab: SpeedGraderPageTab?

    // MARK: - Layout properties

    /// Used to match landscape drawer's segmented control height with the header height.
    @State private var headerHeight: CGFloat = 0

    /// Used to work around an issue which caused the page to re-load after putting the app into background. See `layoutForWidth()` method for more.
    @State private var lastPresentedLayout: Layout = .portrait

    /// We can't measure the view's size because when keyboard appears it shrinks it
    /// and that would cause the layout to switch from portrait to landscape. We use the
    /// navigation controller's view size instead to decide which layout to use.
    private var containerSize: CGSize {
        controller.value.navigationController?.view.frame.size ?? .zero
    }

    /// The parts above the tabs, if the student has handed in a recording.
    @State private var recordingHeaderHeight: CGFloat = 0
    @State private var recordingCardHeight: CGFloat = 0
    /// Without the shorter card for a crowded page. That one would make room, and the two would take turns.
    @State private var recordingCardFullHeight: CGFloat = 0
    @State private var isKeyboardOpen = false

    // MARK: - Misc properties

    @StateObject private var viewModel: SpeedGraderPageViewModel
    @ObservedObject private var landscapeSplitLayoutViewModel: SpeedGraderPageLandscapeSplitLayoutViewModel

    private let handleRefresh: (() -> Void)?

    // MARK: - Init

    init(
        userIndexInSubmissionList: Int,
        viewModel: SpeedGraderPageViewModel,
        landscapeSplitLayoutViewModel: SpeedGraderPageLandscapeSplitLayoutViewModel,
        drawerState: DrawerState = .mid,
        handleRefresh: (() -> Void)?
    ) {
        self._drawerState = State(initialValue: drawerState)
        self.userIndexInSubmissionList = userIndexInSubmissionList
        self._viewModel = StateObject(wrappedValue: viewModel)
        self.landscapeSplitLayoutViewModel = landscapeSplitLayoutViewModel
        self.handleRefresh = handleRefresh
    }

    // MARK: - Body

    var body: some View {
        GeometryReader { geometry in
            let bottomInset = geometry.safeAreaInsets.bottom
            let minHeight = bottomInset + 55 + SpeedGraderTabPicker.height(for: dynamicTypeSize)
            let maxHeight = bottomInset + geometry.size.height
            // At 1/4 of a screen offset, scale to 90% and round corners to 20
            let delta = abs(geometry.frame(in: .global).minX / max(1, geometry.size.width))
            let scale = interpolate(value: delta, fromMin: 0, fromMax: 0.25, toMin: 1, toMax: 0.9)
            let cornerRadius = interpolate(value: delta, fromMin: 0, fromMax: 0.25, toMin: 0, toMax: 20)

            mainLayout(
                bottomInset: bottomInset,
                minHeight: minHeight,
                maxHeight: maxHeight,
                visibleHeight: geometry.size.height
            )
            .cornerRadius(cornerRadius)
            .scaleEffect(scale)
            .edgesIgnoringSafeArea(.bottom)
        }
        .onSizeChange { newSize in
            // These conditions are to avoid reseting the landscape layout when the app is backgrounded or rotated to portrait.
            if layout(for: containerSize) == .landscape, UIApplication.shared.applicationState != .background {
                landscapeSplitLayoutViewModel.updateScreenWidth(newSize.width)
            }
        }
        .tint(viewModel.contextColor)
        .clipped()
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isKeyboardOpen = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardOpen = false }
        .onAppear {
            viewModel.giveUpFocus = { [controller] in controller.view.endEditing(true) }
            // Also when another screen above the page has closed.
            viewModel.didAppear()
        }
        .onDisappear(perform: viewModel.didDisappear)
    }

    @ViewBuilder
    private func mainLayout(
        bottomInset: CGFloat,
        minHeight: CGFloat,
        maxHeight: CGFloat,
        visibleHeight: CGFloat
    ) -> some View {
        switch layout(for: containerSize) {
        case .landscape:
            landscapeLayout(bottomInset: bottomInset)
        case .portrait:
            portraitLayout(minHeight: minHeight, maxHeight: maxHeight, visibleHeight: visibleHeight, bottomInset: bottomInset)
        }
    }

    // MARK: - Landscape layout

    private func landscapeLayout(bottomInset: CGFloat) -> some View {
        HStack(spacing: 0) {
            landscapeLeftColumn(bottomInset: bottomInset)
                .frame(width: landscapeSplitLayoutViewModel.leftColumnWidth)

            AUI.Divider()

            landscapeRightColumn(bottomInset: bottomInset)
                .frame(width: landscapeSplitLayoutViewModel.rightColumnWidth)
                .hidden(landscapeSplitLayoutViewModel.isRightColumnHidden)
        }
        .onAppear { didChangeLayout(to: .landscape) }
        .onChange(of: landscapeSplitLayoutViewModel.isRightColumnHidden) { _, isHidden in
            // Auto focus voiceover on the selected tab when the right column is shown
            if isHidden { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                a11yFocusedTab = selectedTab
            }
        }
    }

    private func landscapeLeftColumn(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            headerView(isLandscapeLayout: true)
                .accessibility(sortPriority: 2)
                .onHeightChange(update: $headerHeight)

            AUI.Divider()

            VStack(alignment: .leading, spacing: 0) {
                if let recording = viewModel.recording {
                    recordingCard(recording, isCrowded: false)
                    similarityScoreView
                    Spacer(minLength: 0)
                } else {
                    if viewModel.hasSubmissions {
                        attemptAndFilePickers
                        AUI.Divider()
                    }

                    ZStack(alignment: .top) {
                        VStack(spacing: 0) {
                            similarityScoreView
                            submissionViewer
                        }
                    }
                    Spacer().frame(height: bottomInset)
                }
            }
            .zIndex(1)
            .accessibility(sortPriority: 1)
        }
    }

    private func landscapeRightColumn(bottomInset: CGFloat) -> some View {
        tabsView(bottomInset: bottomInset, tabsContainerType: .splitView)
    }

    // MARK: - Portrait layout

    private func portraitLayout(
        minHeight: CGFloat,
        maxHeight: CGFloat,
        visibleHeight: CGFloat,
        bottomInset: CGFloat
    ) -> some View {
        let isRecording = viewModel.recording != nil
        let isCrowded = isRecording && hasNoRoomForText(visibleHeight: visibleHeight)
        let topHeight = (isCrowded ? 0 : recordingHeaderHeight) + recordingCardHeight
        let isCoveredByDrawer = drawerState.isFullyOpen && !isRecording

        return ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    headerView(isLandscapeLayout: false)
                    AUI.Divider()
                }
                // Its own height, also while it is not to be seen. With another one it would come and go in turns.
                .fixedSize(horizontal: false, vertical: true)
                .onHeightChange(update: $recordingHeaderHeight)
                .frame(height: isCrowded ? 0 : nil, alignment: .top)
                .clipped()
                .accessibilityHidden(isCrowded || isCoveredByDrawer)

                if let recording = viewModel.recording {
                    VStack(spacing: 0) {
                        recordingCard(recording, isCrowded: isCrowded)
                        similarityScoreView
                    }
                    .onHeightChange { height in
                        recordingCardHeight = height
                        if !isCrowded { recordingCardFullHeight = height }
                    }
                    Spacer(minLength: 0)
                } else {
                    if viewModel.hasSubmissions {
                        attemptAndFilePickers
                            .accessibilityElement(children: .contain)
                            .accessibilityHidden(drawerState.isFullyOpen)
                        AUI.Divider()
                    }

                    VStack(spacing: 0) {
                        similarityScoreView
                        submissionViewer
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityHidden(drawerState.isOpen)

                    Spacer()
                        .frame(height: drawerState.isClosed ? minHeight : (minHeight + maxHeight) / 2)
                }
            }

            DrawerContainer(
                state: $drawerState,
                minHeight: minHeight,
                maxHeight: maxHeight,
                fixedHeight: isRecording ? max(0, maxHeight - topHeight) : nil
            ) {
                tabsView(bottomInset: bottomInset, tabsContainerType: isRecording ? .fixed : .drawer, isPickerHidden: isCrowded)
            }
            // Not modal when it covers the page. With that mark the points and the matrix were missing for a screen reader, most likely because each
            // part of the drawer gets the mark, and only one of them counts then. What is behind the drawer is hidden above.
        }
        .onAppear { didChangeLayout(to: .portrait) }
    }

    /// The player stays while the teacher writes. On a small phone, or with a very large text, the field would have no room then. So the line
    /// with the student and the tabs go away until the keyboard closes.
    private func hasNoRoomForText(visibleHeight: CGFloat) -> Bool {
        let tabsHeight = 28 + SpeedGraderTabPicker.height(for: dynamicTypeSize)
        let roomForText: CGFloat = 120
        return isKeyboardOpen && visibleHeight - recordingHeaderHeight - recordingCardFullHeight - tabsHeight < roomForText
    }

    // MARK: - Components

    private func headerView(isLandscapeLayout: Bool) -> some View {
        SpeedGraderPageHeaderView(
            assignment: viewModel.assignment,
            submission: viewModel.submission,
            isLandscapeLayout: isLandscapeLayout,
            landscapeSplitLayoutViewModel: landscapeSplitLayoutViewModel,
            gradeSavingState: viewModel.gradeSavingStatePublisher,
            gradeSavingFailureTapped: viewModel.gradeSavingFailureTapped,
            gradeNotSavedMessage: { [gradeViewModel = viewModel.gradeViewModel] in gradeViewModel.gradeNotSavedMessage }
        )
    }

    private var similarityScoreView: some View {
        SimilarityScoreView(viewModel.selectedAttempt, file: viewModel.selectedFile)
    }

    private var submissionViewer: some View {
        SubmissionViewer(
            assignment: viewModel.assignment,
            submission: viewModel.selectedAttempt,
            fileID: viewModel.selectedFile?.id,
            handleRefresh: handleRefresh
        )
    }

    // MARK: - Recording

    private func recordingCard(_ recording: RecordingPlayerViewModel.Recording, isCrowded: Bool) -> some View {
        RecordingPlayerCard(player: viewModel.recordingPlayer, recording: recording) {
            if isCrowded {
                studentAndAttempt
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { recordingPickers }
                    // The menu for the attempt has room of its own. The text for one attempt has none.
                    VStack(alignment: .leading, spacing: viewModel.selectedAttemptOfAll == nil ? 8 : 0) { recordingPickers }
                }
            }
        }
    }

    /// While the line with the student is away. A teacher who writes must see who gets the comment, so the name is the last thing to go.
    private var studentAndAttempt: some View {
        HStack(spacing: 0) {
            Text(viewModel.studentName)
                .foregroundStyle(Color.textDarkest)
                .truncationMode(.tail)
            if viewModel.hasSubmissions, !dynamicTypeSize.isAccessibilitySize {
                Text(verbatim: " · " + (viewModel.selectedAttemptOfAll ?? viewModel.selectedAttemptTitle))
                    .foregroundStyle(Color.textDark)
                    .fixedSize()
            }
        }
        .font(.scaledRestrictly(.regular14))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .identifier("SpeedGrader.recording.student")
    }

    @ViewBuilder
    private var recordingPickers: some View {
        if let title = viewModel.selectedAttemptOfAll {
            attemptPicker {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.scaledRestrictly(.semibold14))
                    Image.chevronDown
                        .scaledIcon(size: 16)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color(Brand.shared.linkColor))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
        } else if viewModel.hasSubmissions {
            Text(viewModel.selectedAttemptTitle)
                .font(.scaledRestrictly(.regular14))
                .foregroundStyle(Color.textDark)
        }
        if viewModel.hasMultipleFiles { filePicker }
    }

    // MARK: - Attempt and File pickers

    private var attemptAndFilePickers: some View {
        HStack(alignment: .center, spacing: 12) {
            attemptPicker {
                pickerButton(
                    title: viewModel.selectedAttemptTitle,
                    icon: .resetHistoryLine,
                    count: nil, // not displaying count badge, partly to sidestep the issue of missing attempt numbers
                    truncationMode: .head
                )
            }

            if viewModel.hasMultipleFiles { filePicker }
        }
        .paddingStyle(.horizontal, .standard)
        .padding(.vertical, 6)
        .dynamicTypeSize(...SpeedGraderTabPicker.largestSize)
    }

    private func attemptPicker(@ViewBuilder label: () -> some View) -> some View {
        AUI.PickerMenu(
            selectedId: Binding(
                get: { viewModel.selectedAttemptNumber },
                set: { attemptPickerDidSelect(index: $0) }
            ),
            allOptions: viewModel.attemptPickerOptions,
            label: label
        )
        .accessibilityShowsLargeContentViewer {
            Text(viewModel.selectedAttemptTitle)
        }
    }

    private var filePicker: some View {
        AUI.PickerMenu(
            selectedId: Binding(
                get: { viewModel.selectedFile?.id },
                set: { filePickerDidSelect(id: $0) }
            ),
            allOptions: viewModel.filePickerOptions,
            label: {
                pickerButton(
                    title: viewModel.selectedFileName,
                    icon: .documentLine,
                    count: viewModel.filePickerOptions.count,
                    truncationMode: .tail
                )
            }
        )
        .accessibilityLabel(Text("File \(viewModel.selectedFileNumber) of \(viewModel.filePickerOptions.count)", bundle: .teacher, comment: "Example: File 1 of 2"))
        .accessibilityValue(viewModel.selectedFileName)
        .accessibilityShowsLargeContentViewer {
            Text(viewModel.selectedFileName)
        }
    }

    private func attemptPickerDidSelect(index: Int) {
        withTransaction(.exclusive()) {
            viewModel.didSelectAttempt(attemptNumber: index)
        }
    }

    private func filePickerDidSelect(id: String?) {
        viewModel.didSelectFile(fileId: id)
        snapDrawer(to: .min)
    }

    private func pickerButton(title: String, icon: Image, count: Int?, truncationMode: Text.TruncationMode) -> some View {
        HStack(spacing: 8) {
            icon.scaledIcon(size: 18)
                .instBadge(count, style: .hostSize18, isOverlayed: false, color: viewModel.contextColor)
                .accessibilityHidden(true)
            Text(title)
                .font(.scaledRestrictly(.regular16))
        }
        .lineLimit(1)
        .truncationMode(truncationMode)
        .foregroundStyle(viewModel.contextColor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .elevation(.pill, background: .backgroundLightestElevated)
    }

    // MARK: - Drawer

    private func tabsView(
        bottomInset: CGFloat,
        tabsContainerType: SpeedGraderPageTabsView.ContainerType,
        isPickerHidden: Bool = false
    ) -> some View {
        SpeedGraderPageTabsView(
            containerType: tabsContainerType,
            bottomInset: bottomInset,
            isPickerHidden: isPickerHidden,
            isNotSavedLineHidden: tabsContainerType == .fixed && isKeyboardOpen,
            selectedTab: $selectedTab,
            a11yFocusedTab: _a11yFocusedTab,
            drawerState: $drawerState,
            splitViewHeaderHeight: $headerHeight,
            viewModel: viewModel
        )
    }

    private func snapDrawer(to state: DrawerState) {
        withTransaction(DrawerState.transaction) {
            drawerState = state
        }
    }

    // MARK: - Rotation

    private func layout(for size: CGSize) -> Layout {
        // On iPads if the app is backgrounded then it changes the device orientation back and forth causing the UI to re-render and the submission to re-load.
        // To overcome this we force the last presented layout in case the app is in the background.
        guard UIApplication.shared.applicationState != .background else {
            return lastPresentedLayout
        }

        return size.width > size.height ? .landscape : .portrait
    }

    private func didChangeLayout(to layout: Layout) {
        lastPresentedLayout = layout
    }
}

// MARK: - Private helpers

private func interpolate(value: CGFloat, fromMin: CGFloat, fromMax: CGFloat, toMin: CGFloat, toMax: CGFloat) -> CGFloat {
    let bounded = max(fromMin, min(value, fromMax))
    return (((toMax - toMin) / (fromMax - fromMin)) * (bounded - fromMin)) + toMin
}

#if DEBUG

#Preview {
    SpeedGraderAssembly.makeSpeedGraderViewControllerPreview(state: .data)
}

#endif
