//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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
import Foundation
import SwiftUI

struct SpeedGraderPageTabsView: View {

    enum ContainerType {
        case drawer
        case splitView
        /// Below the player of a recording.
        case fixed
    }

    @Environment(\.viewController) private var controller
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let containerType: ContainerType
    private let bottomInset: CGFloat
    /// While the teacher writes on a small phone.
    private let isPickerHidden: Bool
    /// Below a player there is hardly room for the field while the keyboard is open.
    private let isNotSavedLineHidden: Bool

    @Binding private var selectedTab: SpeedGraderPageTab
    @AccessibilityFocusState private var a11yFocusedTab: SpeedGraderPageTab?
    @Binding private var drawerState: DrawerState
    @Binding private var splitViewHeaderHeight: CGFloat

    @StateObject private var viewModel: SpeedGraderPageViewModel

    init(
        containerType: ContainerType,
        bottomInset: CGFloat,
        isPickerHidden: Bool = false,
        isNotSavedLineHidden: Bool = false,
        selectedTab: Binding<SpeedGraderPageTab>,
        a11yFocusedTab: AccessibilityFocusState<SpeedGraderPageTab?>,
        drawerState: Binding<DrawerState>,
        splitViewHeaderHeight: Binding<CGFloat>,
        viewModel: SpeedGraderPageViewModel
    ) {
        self.containerType = containerType
        self.bottomInset = bottomInset
        self.isPickerHidden = isPickerHidden
        self.isNotSavedLineHidden = isNotSavedLineHidden
        self._selectedTab = selectedTab
        self._a11yFocusedTab = a11yFocusedTab
        self._drawerState = drawerState
        self._splitViewHeaderHeight = splitViewHeaderHeight

        self._viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch containerType {
                case .drawer:
                    tabPicker(shouldOpenDrawerIfNeeded: true)
                        .padding(.bottom, 16)
                case .splitView:
                    tabPicker(shouldOpenDrawerIfNeeded: false)
                        .frame(height: splitViewHeaderHeight)
                case .fixed:
                    tabPicker(shouldOpenDrawerIfNeeded: false)
                        .padding(.bottom, 12)
                }
            }
            .frame(height: isPickerHidden ? 0 : nil)
            .clipped()
            .accessibilityHidden(isPickerHidden)
            .padding(.horizontal, 16)
            .onChange(of: selectedTab) {
                if containerType == .drawer, drawerState.isClosed {
                    snapDrawer(to: .mid)
                }
                controller.view.endEditing(true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    a11yFocusedTab = selectedTab
                }
            }
            .identifier("SpeedGrader.toolPicker")

            AUI.Divider()

            if !isNotSavedLineHidden {
                GradeNotSavedLine(viewModel: viewModel.gradeViewModel)
                    // A closed drawer ends above it, and the mark beside the student is to be seen then.
                    .accessibilityHidden(containerType == .drawer && drawerState.isClosed)
            }

            GeometryReader { geometry in
                HStack(spacing: 0) {
                    gradesTab(geometry: geometry)
                    detailsTab(geometry: geometry)
                }
                .frame(width: geometry.size.width, alignment: .leading)
                .background(Color.backgroundLightest)
                .offset(x: -CGFloat(selectedTab.rawValue) * geometry.size.width)
            }
            // Since we are offsetting the content, we need to clip it to avoid showing other tabs outside of the drawer.
            .clipped()
            // Clipping won't prevent user interaction so we need to limit it not to swallow touches outside of the drawer.
            .contentShape(Rectangle())
        }
    }

    private func tabPicker(shouldOpenDrawerIfNeeded: Bool) -> some View {
        SpeedGraderTabPicker(
            tabs: SpeedGraderPageTab.allCases.map { .init(title: tabTitle($0), shortTitle: shortTabTitle($0)) },
            selectedIndex: Binding(
                get: { selectedTab.rawValue },
                set: { selectedTab = SpeedGraderPageTab(rawValue: $0) ?? selectedTab }
            ),
            onTapSelected: {
                if shouldOpenDrawerIfNeeded, drawerState.isClosed { snapDrawer(to: .mid) }
            }
        )
        // A screen reader reads the whole words, also where the control shows the short ones.
        .accessibilityRepresentation {
            HStack(spacing: 0) {
                ForEach(SpeedGraderPageTab.allCases, id: \.self) { tab in
                    Button(tabTitle(tab)) {
                        if shouldOpenDrawerIfNeeded, tab == selectedTab, drawerState.isClosed { snapDrawer(to: .mid) }
                        selectedTab = tab
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(tab == selectedTab ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Tab Contents

    @ViewBuilder
    private func gradesTab(geometry: GeometryProxy) -> some View {
        let attempt = Binding { viewModel.selectedAttemptNumber } set: {
            viewModel.didSelectAttempt(attemptNumber: $0)
            snapDrawer(to: .min)
        }

        let fileID = Binding { viewModel.selectedFile?.id } set: {
            viewModel.didSelectFile(fileId: $0)
            snapDrawer(to: .min)
        }

        VStack(spacing: 0) {
            SpeedGraderSubmissionGradesView(
                assignment: viewModel.assignment,
                containerHeight: geometry.size.height,
                attempt: attempt,
                fileID: fileID,
                gradeViewModel: viewModel.gradeViewModel,
                gradeStatusViewModel: viewModel.gradeStatusViewModel,
                commentListViewModel: viewModel.commentListViewModel,
                rubricsViewModel: viewModel.rubricsViewModel,
                isRecording: viewModel.recording != nil
            )
            .clipped()
            Spacer().frame(height: bottomInset)
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!isTabOnScreen(.grades))
        .accessibilityFocused($a11yFocusedTab, equals: .grades)
    }

    @ViewBuilder
    private func detailsTab(geometry: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            detailsTabContent
                .clipped()
            Spacer().frame(height: bottomInset)
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!isTabOnScreen(.details))
        .accessibilityFocused($a11yFocusedTab, equals: .details)
    }

    private var detailsTabContent: some View {
        BaseScreen(
            state: viewModel.isDetailsTabEmpty ? .empty : .data,
            config: .init(
                refreshable: false,
                emptyPandaConfig: .empty(
                    title: String(localized: "We don’t have further details for this Student and Assignment", bundle: .teacher),
                    subtitle: nil
                )
            )
        ) { _ in
            VStack(spacing: 0) {
                AUI.TopDivider()

                StudentFileShareRow(sharer: viewModel.fileSharer)

                if viewModel.submissionWordCountViewModel.hasContent {
                    AUI.LabelValueCell(
                        label: Text("Word Count", bundle: .teacher),
                        value: viewModel.submissionWordCountViewModel.wordCount
                    )
                }

                if viewModel.studentNotesViewModel.hasContent {
                    StudentNotesView(viewModel: viewModel.studentNotesViewModel)
                }
            }
        }
    }

    // MARK: - Private helpers

    private func snapDrawer(to state: DrawerState) {
        withTransaction(DrawerState.transaction) {
            drawerState = state
        }
    }

    private func isTabOnScreen(_ tab: SpeedGraderPageTab) -> Bool {
        let isTabSelected = (self.selectedTab == tab)

        switch containerType {
        case .drawer:
            return (drawerState.isOpen && isTabSelected)
        case .splitView, .fixed:
            return isTabSelected
        }
    }

    private func shortTabTitle(_ tab: SpeedGraderPageTab) -> String {
        switch tab {
        case .details: tabTitle(tab)
        case .grades: String(localized: "Grade", bundle: .teacher)
        }
    }

    private func tabTitle(_ tab: SpeedGraderPageTab) -> String {
        switch tab {
        case .details:
            String(localized: "Details", bundle: .teacher)
        case .grades:
            if viewModel.assignment.hasRubrics {
                String(localized: "Grade & Rubric", bundle: .teacher)
            } else {
                String(localized: "Grade", bundle: .teacher)
            }
        }
    }
}

#if DEBUG

#Preview {
    SpeedGraderAssembly.makeSpeedGraderViewControllerPreview(state: .data)
}

#endif
