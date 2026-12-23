// SPDX-License-Identifier: CPAL-1.0
// Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
//
// The contents of this file are subject to the Common Public Attribution License
// Version 1.0 (the "License"); you may not use this file except in compliance
// with the License. You may obtain a copy of the License at
// https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
// Public License Version 1.1 but Sections 14 and 15 have been added to cover use
// of software over a computer network and provide for limited attribution for
// the Original Developer. In addition, Exhibit A has been modified to be
// consistent with Exhibit B.
//
// Software distributed under the License is distributed on an "AS IS" basis,
// WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
// the specific language governing rights and limitations under the License.
//
// The Original Code is MacAutomate.
// The Initial Developer of the Original Code is Daniel Cook (cook0001).
// Commercial dual-licensing is available at https://patchcraft.dev/licensing/.

import AppKit
import PowerAutomateCore
import SwiftUI

struct WorkspaceCanvasPane: View {
    @Binding var flow: FlowDocument
    @Binding var activeSubflowName: String
    @Binding var selectedStepIds: Set<UUID>
    @Binding var showFindBar: Bool
    let activeExecutingSubflow: String
    let activeExecutingStepIndex: Int?
    let runStatus: RunStatus
    let validationIssues: [FlowValidationIssue]
    let onEditStep: (FlowStep) -> Void
    let onDropActionId: (String, Int?) -> Void
    let onRunFromStep: (Int) -> Void
    let onSetNextStep: (Int) -> Void
    let onCommitUndoableChange: () -> Void
    var onUndo: (() -> Void)? = nil
    var onRedo: (() -> Void)? = nil

    @State private var showNewSubflowSheet = false
    @State private var newSubflowName = ""
    @State private var renameTargetSubflow: String? = nil
    @State private var renameText = ""
    @State private var pendingDeleteSubflow: (subflow: Subflow, refCount: Int)? = nil

    @State private var selectionAnchorIndex: Int? = nil
    @State private var collapsedBlockStarts: Set<UUID> = []
    @State private var dropTargetIndex: Int? = nil
    @State private var hoveredGutterStepId: UUID? = nil

    @State private var findQuery = ""
    @State private var replaceText = ""
    @State private var showReplaceRow = false
    @State private var searchAllSubflows = true
    @State private var findMatchCursor = 0
    @FocusState private var isCanvasFocused: Bool
    @FocusState private var isFindFocused: Bool

    private var currentSubflowIndex: Int {
        flow.subflows.firstIndex(where: { $0.name == activeSubflowName }) ?? 0
    }

    private var currentSteps: [FlowStep] {
        guard flow.subflows.indices.contains(currentSubflowIndex) else { return [] }
        return flow.subflows[currentSubflowIndex].steps
    }

    var body: some View {
        let structure = BlockStructureInfo.analyze(steps: currentSteps)
        let issuesByStep = buildIssuesByStep()

        VStack(spacing: 0) {
            subflowTabBar
            if showFindBar {
                Divider()
                findAndReplaceBar
            }
            Divider()
            stepCanvas(structure: structure, issuesByStep: issuesByStep)
        }
        .background(PADTheme.surfacePrimary)
        .onChange(of: showFindBar) { _, shown in
            if shown { isFindFocused = true }
        }
        .sheet(isPresented: $showNewSubflowSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("New Subflow").font(.headline)
                TextField("Subflow name", text: $newSubflowName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { showNewSubflowSheet = false }
                    Button("Create") {
                        let clean = newSubflowName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty && !flow.subflows.contains(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame }) {
                            onCommitUndoableChange()
                            flow.subflows.append(Subflow(name: clean))
                            activeSubflowName = clean
                        }
                        newSubflowName = ""
                        showNewSubflowSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 280)
        }
        .sheet(item: Binding(
            get: { renameTargetSubflow.map { SubflowRenameItem(name: $0) } },
            set: { renameTargetSubflow = $0?.name }
        )) { item in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Subflow").font(.headline)
                TextField("Name", text: $renameText)
                    .textFieldStyle(.roundedBorder)
                Text("References in Run subflow and On error rules will update automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { renameTargetSubflow = nil }
                    Button("Rename") {
                        let clean = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty,
                           !flow.subflows.contains(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame && $0.name != item.name }) {
                            renameSubflowAndRefactorReferences(from: item.name, to: clean)
                        }
                        renameTargetSubflow = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PADTheme.brandBlue)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 310)
        }
        .alert("Delete Referenced Subflow?", isPresented: Binding(
            get: { pendingDeleteSubflow != nil },
            set: { if !$0 { pendingDeleteSubflow = nil } }
        )) {
            Button("Cancel", role: .cancel) { pendingDeleteSubflow = nil }
            Button("Delete", role: .destructive) {
                if let target = pendingDeleteSubflow?.subflow {
                    performDeleteSubflow(target)
                }
                pendingDeleteSubflow = nil
            }
        } message: {
            Text("Subflow '\(pendingDeleteSubflow?.subflow.name ?? "")' is referenced \(pendingDeleteSubflow?.refCount ?? 0) time(s) in this flow. Delete anyway?")
        }
    }

    // MARK: - Subflow Tabs

    private var subflowTabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(flow.subflows) { sub in
                    let isSelected = sub.name == activeSubflowName
                    let hasError = validationIssues.contains { $0.subflowName == sub.name && $0.severity == .error }
                    HStack(spacing: 6) {
                        Image(systemName: sub.name == "Main" ? "play.square" : "square.stack.3d.up")
                            .font(.system(size: 11))
                        Text(sub.name)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        if hasError {
                            Circle()
                                .fill(PADTheme.errorRed)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(isSelected ? PADTheme.surfacePrimary : Color.clear)
                    .overlay(alignment: .bottom) {
                        if isSelected {
                            Rectangle().fill(PADTheme.brandBlue).frame(height: 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        activeSubflowName = sub.name
                        selectedStepIds.removeAll()
                        selectionAnchorIndex = nil
                    }
                    .contextMenu {
                        if sub.name != "Main" {
                            Button("Rename...") {
                                renameText = sub.name
                                renameTargetSubflow = sub.name
                            }
                            Button("Delete", role: .destructive) {
                                let refs = countReferences(toSubflow: sub.name)
                                if refs > 0 {
                                    pendingDeleteSubflow = (sub, refs)
                                } else {
                                    performDeleteSubflow(sub)
                                }
                            }
                        }
                    }
                }

                Button {
                    newSubflowName = nextSubflowName()
                    showNewSubflowSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(6)
                }
                .buttonStyle(.plain)
                .help("Create a new subflow")
            }
            .padding(.horizontal, 6)
        }
        .background(PADTheme.surfaceSecondary)
    }

    // MARK: - Find & Replace Bar

    private struct FindMatch: Equatable {
        let subflowName: String
        let stepIndex: Int
        let stepId: UUID
    }

    private var findMatches: [FindMatch] {
        let q = findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let targets = searchAllSubflows ? flow.subflows : flow.subflows.filter { $0.name == activeSubflowName }
        var hits: [FindMatch] = []
        for sub in targets {
            for (idx, step) in sub.steps.enumerated() {
                if stepMatchesQuery(step, index: idx, query: q) {
                    hits.append(FindMatch(subflowName: sub.name, stepIndex: idx, stepId: step.id))
                }
            }
        }
        return hits
    }

    private func stepMatchesQuery(_ step: FlowStep, index: Int, query: String) -> Bool {
        let def = ActionCatalog.shared.action(id: step.actionId)
        return "\(index + 1)" == query
            || step.actionId.localizedCaseInsensitiveContains(query)
            || (def?.name.localizedCaseInsensitiveContains(query) ?? false)
            || (step.comment?.localizedCaseInsensitiveContains(query) ?? false)
            || step.parameters.values.contains { $0.localizedCaseInsensitiveContains(query) }
            || step.outputVariables.values.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    private var findAndReplaceBar: some View {
        let matches = findMatches
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    showReplaceRow.toggle()
                } label: {
                    Image(systemName: showReplaceRow ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help("Toggle Replace")

                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Find in steps...", text: $findQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                    .frame(maxWidth: 220)
                    .focused($isFindFocused)
                    .onSubmit { navigateFind(delta: 1, matches: matches) }

                Toggle("All subflows", isOn: $searchAllSubflows)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                if !findQuery.isEmpty {
                    let displayIndex = matches.isEmpty ? 0 : ((findMatchCursor % matches.count) + matches.count) % matches.count + 1
                    Text("\(displayIndex)/\(matches.count)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 34)
                }

                Button { navigateFind(delta: -1, matches: matches) } label: { Image(systemName: "chevron.up") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(matches.isEmpty)

                Button { navigateFind(delta: 1, matches: matches) } label: { Image(systemName: "chevron.down") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(matches.isEmpty)

                Spacer()

                Button {
                    showFindBar = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Close Find (Esc)")
            }

            if showReplaceRow {
                HStack(spacing: 6) {
                    Spacer().frame(width: 24)
                    TextField("Replace with...", text: $replaceText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                        .frame(maxWidth: 220)

                    Button("Replace") {
                        replaceCurrentMatch(matches: matches)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(matches.isEmpty || findQuery.isEmpty)

                    Button("Replace All") {
                        replaceAllMatches()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(matches.isEmpty || findQuery.isEmpty)

                    Spacer()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(PADTheme.surfaceSecondary)
    }

    private func navigateFind(delta: Int, matches: [FindMatch]) {
        guard !matches.isEmpty else { return }
        findMatchCursor = ((findMatchCursor + delta) % matches.count + matches.count) % matches.count
        let hit = matches[findMatchCursor]
        if activeSubflowName != hit.subflowName {
            activeSubflowName = hit.subflowName
        }
        selectedStepIds = [hit.stepId]
        selectionAnchorIndex = hit.stepIndex
    }

    private func replaceCurrentMatch(matches: [FindMatch]) {
        guard !findQuery.isEmpty, !matches.isEmpty else { return }
        let idx = ((findMatchCursor % matches.count) + matches.count) % matches.count
        let hit = matches[idx]
        guard let subIdx = flow.subflows.firstIndex(where: { $0.name == hit.subflowName }),
              hit.stepIndex < flow.subflows[subIdx].steps.count else { return }
        onCommitUndoableChange()
        replaceInStep(&flow.subflows[subIdx].steps[hit.stepIndex], find: findQuery, replacement: replaceText)
    }

    private func replaceAllMatches() {
        guard !findQuery.isEmpty else { return }
        onCommitUndoableChange()
        for subIdx in flow.subflows.indices {
            if !searchAllSubflows && flow.subflows[subIdx].name != activeSubflowName { continue }
            for stepIdx in flow.subflows[subIdx].steps.indices {
                replaceInStep(&flow.subflows[subIdx].steps[stepIdx], find: findQuery, replacement: replaceText)
            }
        }
    }

    private func replaceInStep(_ step: inout FlowStep, find: String, replacement: String) {
        for (k, v) in step.parameters {
            let replaced = v.replacingOccurrences(of: find, with: replacement, options: .caseInsensitive)
            if replaced != v { step.parameters[k] = replaced }
        }
        for (k, v) in step.outputVariables {
            let replaced = v.replacingOccurrences(of: find, with: replacement, options: .caseInsensitive)
            if replaced != v { step.outputVariables[k] = replaced }
        }
        if let note = step.comment {
            let replaced = note.replacingOccurrences(of: find, with: replacement, options: .caseInsensitive)
            if replaced != note { step.comment = replaced }
        }
    }

    // MARK: - Step Canvas

    private func visibleStepRows(structure: BlockStructureInfo) -> [(index: Int, step: FlowStep, hiddenCount: Int)] {
        var rows: [(Int, FlowStep, Int)] = []
        var idx = 0
        while idx < currentSteps.count {
            let step = currentSteps[idx]
            if collapsedBlockStarts.contains(step.id),
               let endIdx = structure.blockEndForStart[idx],
               endIdx > idx {
                rows.append((idx, step, endIdx - idx))
                idx = endIdx + 1
            } else {
                rows.append((idx, step, 0))
                idx += 1
            }
        }
        return rows
    }

    @ViewBuilder
    private func stepCanvas(structure: BlockStructureInfo, issuesByStep: [UUID: [FlowValidationIssue]]) -> some View {
        let rows = visibleStepRows(structure: structure)
        if currentSteps.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 32))
                    .foregroundStyle(PADTheme.brandBlue.opacity(0.75))
                Text("Drag an action here or double-click in Actions")
                    .font(.system(size: 13.5, weight: .medium))
                Text("Build your flow with actions from the left pane, paste Robin steps (⌘V), or use Recorder.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focusable()
            .focused($isCanvasFocused)
            .onTapGesture { isCanvasFocused = true }
            .onKeyPress(phases: .down) { handleCanvasKeyPress($0, structure: structure) }
            .dropDestination(for: String.self) { items, _ in
                for actionId in items {
                    onDropActionId(actionId, nil)
                }
                return true
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows, id: \.step.id) { row in
                            let idx = row.index
                            let step = row.step
                            let indent = idx < structure.indentLevels.count ? structure.indentLevels[idx] : 0
                            let isExecutingHere = (runStatus == .running || runStatus == .paused)
                                && activeExecutingSubflow == activeSubflowName
                                && activeExecutingStepIndex == idx
                            let isSelected = selectedStepIds.contains(step.id)
                            let def = ActionCatalog.shared.action(id: step.actionId)
                            let canCollapse = def?.blockRole == .blockStart && structure.blockEndForStart[idx] != nil
                            let stepIssues = issuesByStep[step.id] ?? []

                            stepRow(
                                index: idx,
                                step: step,
                                definition: def,
                                indent: indent,
                                isSelected: isSelected,
                                isExecutingHere: isExecutingHere,
                                canCollapse: canCollapse,
                                isCollapsed: collapsedBlockStarts.contains(step.id),
                                hiddenCount: row.hiddenCount,
                                issues: stepIssues,
                                structure: structure
                            )
                            .id(step.id)
                            .overlay(alignment: .top) {
                                if dropTargetIndex == idx {
                                    Rectangle()
                                        .fill(PADTheme.brandBlue)
                                        .frame(height: 2.5)
                                }
                            }
                            .dropDestination(for: String.self) { items, _ in
                                dropTargetIndex = nil
                                for payload in items {
                                    if let draggedStepUUID = UUID(uuidString: payload),
                                       let fromIdx = currentSteps.firstIndex(where: { $0.id == draggedStepUUID }) {
                                        let gap = fromIdx < idx ? (idx + 1) : idx
                                        moveStep(from: fromIdx, to: gap)
                                    } else {
                                        onDropActionId(payload, idx)
                                    }
                                }
                                return true
                            } isTargeted: { targeted in
                                if targeted {
                                    dropTargetIndex = idx
                                } else if dropTargetIndex == idx {
                                    dropTargetIndex = nil
                                }
                            }
                        }

                        Color.clear
                            .frame(height: 90)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedStepIds.removeAll()
                                selectionAnchorIndex = nil
                                isCanvasFocused = true
                            }
                            .overlay(alignment: .top) {
                                if dropTargetIndex == currentSteps.count {
                                    Rectangle()
                                        .fill(PADTheme.brandBlue)
                                        .frame(height: 2.5)
                                }
                            }
                            .dropDestination(for: String.self) { items, _ in
                                dropTargetIndex = nil
                                for payload in items {
                                    if let draggedStepUUID = UUID(uuidString: payload),
                                       let fromIdx = currentSteps.firstIndex(where: { $0.id == draggedStepUUID }) {
                                        moveStep(from: fromIdx, to: currentSteps.count)
                                    } else {
                                        onDropActionId(payload, nil)
                                    }
                                }
                                return true
                            } isTargeted: { targeted in
                                if targeted {
                                    dropTargetIndex = currentSteps.count
                                } else if dropTargetIndex == currentSteps.count {
                                    dropTargetIndex = nil
                                }
                            }
                    }
                    .padding(.vertical, 6)
                }
                .onChange(of: activeExecutingStepIndex) { _, nextIdx in
                    guard let nextIdx,
                          activeExecutingSubflow == activeSubflowName,
                          nextIdx >= 0, nextIdx < currentSteps.count else { return }
                    let targetId = currentSteps[nextIdx].id
                    withAnimation(.easeInOut(duration: 0.15)) {
                        proxy.scrollTo(targetId, anchor: .center)
                    }
                }
                .onChange(of: selectedStepIds) { _, ids in
                    if ids.count == 1, let targetId = ids.first {
                        proxy.scrollTo(targetId)
                    }
                }
            }
            .focusable()
            .focused($isCanvasFocused)
            .onMoveCommand { dir in
                guard !currentSteps.isEmpty else { return }
                switch dir {
                case .up:
                    let next = max(0, (primarySelectedIndex ?? 1) - 1)
                    selectSingle(index: next)
                case .down:
                    let next = min(currentSteps.count - 1, (primarySelectedIndex ?? -1) + 1)
                    selectSingle(index: next)
                default: break
                }
            }
            .onKeyPress(phases: .down) { press in
                handleCanvasKeyPress(press, structure: structure)
            }
        }
    }

    private func stepRow(
        index: Int,
        step: FlowStep,
        definition: ActionDefinition?,
        indent: Int,
        isSelected: Bool,
        isExecutingHere: Bool,
        canCollapse: Bool,
        isCollapsed: Bool,
        hiddenCount: Int,
        issues: [FlowValidationIssue],
        structure: BlockStructureInfo
    ) -> some View {
        let sentence = definition?.displaySentence(for: step, uiElements: flow.uiElements, images: flow.images) ?? step.actionId
        let isComment = step.actionId == "flow.comment"
        let hasError = issues.contains { $0.severity == .error }
        let hasWarning = issues.contains { $0.severity == .warning }
        let isGutterHovered = hoveredGutterStepId == step.id

        return HStack(spacing: 0) {
            // Breakpoint & execution arrow gutter (non-overlapping)
            HStack(spacing: 2) {
                ZStack {
                    if step.hasBreakpoint {
                        Circle()
                            .fill(PADTheme.errorRed)
                            .frame(width: 8, height: 8)
                    } else if isGutterHovered {
                        Circle()
                            .fill(PADTheme.errorRed.opacity(0.35))
                            .frame(width: 7, height: 7)
                    }
                }
                .frame(width: 12, height: 24)

                ZStack {
                    if isExecutingHere {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(PADTheme.warningAmber)
                    }
                }
                .frame(width: 11, height: 24)
            }
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
            .onHover { hovering in
                hoveredGutterStepId = hovering ? step.id : (hoveredGutterStepId == step.id ? nil : hoveredGutterStepId)
            }
            .onTapGesture {
                toggleBreakpoint(at: index)
            }
            .help("Click to toggle breakpoint")

            // Line number
            Text("\(index + 1)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
                .padding(.trailing, 8)

            // Block indentation guide rails
            if indent > 0 {
                HStack(spacing: 0) {
                    ForEach(0..<indent, id: \.self) { _ in
                        Rectangle()
                            .fill(PADTheme.borderSubtle.opacity(0.75))
                            .frame(width: 1)
                            .padding(.horizontal, 9)
                    }
                }
            }

            // Collapsible block chevron
            if canCollapse {
                Button {
                    if isCollapsed { collapsedBlockStarts.remove(step.id) }
                    else { collapsedBlockStarts.insert(step.id) }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 18)
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? "Expand block" : "Collapse block")
            } else {
                Color.clear.frame(width: 16, height: 1)
            }

            if let def = definition {
                CategoryBadgeView(category: def.category, size: 18)
                    .padding(.trailing, 8)
                    .opacity(step.isEnabled ? 1.0 : 0.45)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    HighlightedStepText(sentence: sentence, isComment: isComment, isDisabled: !step.isEnabled)
                    if isCollapsed && hiddenCount > 0 {
                        Text("(\(hiddenCount) hidden)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                if let note = step.comment, !note.isEmpty {
                    Text("// \(note)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if hasError || hasWarning {
                Image(systemName: hasError ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(hasError ? PADTheme.errorRed : PADTheme.warningAmber)
                    .help(issues.map(\.message).joined(separator: "\n"))
            }

            if step.onError.isCustomized {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 11))
                    .foregroundStyle(PADTheme.brandBlue)
                    .help("Custom error handling configured")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background(rowBackground(isExecuting: isExecutingHere, isSelected: isSelected))
        .overlay(alignment: .bottom) {
            Divider().opacity(0.35)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            handleRowClick(index: index, stepId: step.id)
        }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            selectSingle(index: index)
            isCanvasFocused = true
            onEditStep(step)
        })
        .draggable(step.id.uuidString)
        .contextMenu {
            let indices = targetIndicesForContextMenu(clickedIndex: index, clickedId: step.id)
            if indices.count == 1 {
                Button("Edit action") { onEditStep(step) }
                Button("Run from here") { onRunFromStep(index) }
                if runStatus == .paused {
                    Button("Set next action") { onSetNextStep(index) }
                }
                Divider()
                Button(step.hasBreakpoint ? "Remove breakpoint" : "Toggle breakpoint") {
                    toggleBreakpoint(at: index)
                }
            }

            let allDisabled = indices.allSatisfy { !currentSteps[$0].isEnabled }
            Button(allDisabled ? "Enable \(indices.count > 1 ? "\(indices.count) actions" : "action")" : "Disable \(indices.count > 1 ? "\(indices.count) actions" : "action")") {
                setEnabled(indices: indices, enabled: allDisabled)
            }

            Divider()
            Button("Cut") { cutSteps(indices: indices) }
            Button("Copy") { copyStepsToPasteboard(indices: indices) }
            if pasteboardHasRobinText() {
                Button("Paste below") { pasteStepsFromPasteboard(after: indices.max() ?? index) }
            }
            Button("Duplicate") { duplicateSteps(indices: indices) }

            if indices.count == 1 {
                Button("Move up") { if index > 0 { moveStep(from: index, to: index - 1) } }
                Button("Move down") { if index + 1 < currentSteps.count { moveStep(from: index, to: index + 2) } }
            }

            Menu("Surround with...") {
                Button("On block error") { surround(indices: indices, startId: "flow.on_block_error", endId: "flow.end_block_error") }
                Button("If") { surround(indices: indices, startId: "conditionals.if", endId: "conditionals.end") }
                Button("Loop") { surround(indices: indices, startId: "loops.loop", endId: "loops.end") }
                Button("Region") { surround(indices: indices, startId: "flow.region", endId: "flow.end_region") }
            }

            Divider()
            if indices.count == 1, let endIdx = structure.blockEndForStart[index], endIdx > index {
                Button("Delete entire block (\(endIdx - index + 1) lines)", role: .destructive) {
                    deleteSteps(indices: Array(index...endIdx))
                }
            }
            Button(indices.count > 1 ? "Delete \(indices.count) actions" : "Delete", role: .destructive) {
                deleteSteps(indices: indices)
            }
        }
    }

    // MARK: - Selection, Keyboard & Clipboard (Lossless Robin)

    private func handleRowClick(index: Int, stepId: UUID) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift), let anchor = selectionAnchorIndex {
            let low = min(anchor, index)
            let high = max(anchor, index)
            selectedStepIds = Set(currentSteps[low...high].map(\.id))
        } else if flags.contains(.command) {
            if selectedStepIds.contains(stepId) {
                selectedStepIds.remove(stepId)
            } else {
                selectedStepIds.insert(stepId)
            }
            selectionAnchorIndex = index
        } else {
            selectedStepIds = [stepId]
            selectionAnchorIndex = index
        }
        isCanvasFocused = true
    }

    private func selectSingle(index: Int) {
        guard currentSteps.indices.contains(index) else { return }
        selectedStepIds = [currentSteps[index].id]
        selectionAnchorIndex = index
    }

    private var selectedIndicesOrdered: [Int] {
        currentSteps.enumerated().compactMap { selectedStepIds.contains($0.element.id) ? $0.offset : nil }
    }

    private var primarySelectedIndex: Int? {
        if let anchor = selectionAnchorIndex,
           currentSteps.indices.contains(anchor),
           selectedStepIds.contains(currentSteps[anchor].id) {
            return anchor
        }
        return selectedIndicesOrdered.first
    }

    private func targetIndicesForContextMenu(clickedIndex: Int, clickedId: UUID) -> [Int] {
        if selectedStepIds.contains(clickedId) {
            let ordered = selectedIndicesOrdered
            return ordered.isEmpty ? [clickedIndex] : ordered
        }
        return [clickedIndex]
    }

    private func handleCanvasKeyPress(_ press: KeyPress, structure: BlockStructureInfo) -> KeyPress.Result {
        if press.key == .escape && showFindBar {
            showFindBar = false
            return .handled
        }
        if press.key == .return && press.modifiers.isEmpty {
            if let idx = primarySelectedIndex, selectedIndicesOrdered.count == 1 {
                onEditStep(currentSteps[idx])
                return .handled
            }
            return .ignored
        }
        if (press.key == .delete || press.key == .deleteForward) && (press.modifiers.isEmpty || press.modifiers == .command) {
            let indices = selectedIndicesOrdered
            if !indices.isEmpty {
                deleteSteps(indices: indices)
                return .handled
            }
            return .ignored
        }
        if press.modifiers == [.command, .shift], press.characters.lowercased() == "z" {
            onRedo?()
            return .handled
        }
        guard press.modifiers == .command else { return .ignored }
        let indices = selectedIndicesOrdered
        switch press.characters.lowercased() {
        case "a":
            selectedStepIds = Set(currentSteps.map(\.id))
            return .handled
        case "f":
            showFindBar = true
            isFindFocused = true
            return .handled
        case "z":
            onUndo?()
            return .handled
        case "b":
            if let idx = primarySelectedIndex { toggleBreakpoint(at: idx); return .handled }
        case "/":
            if !indices.isEmpty {
                let allDisabled = indices.allSatisfy { !currentSteps[$0].isEnabled }
                setEnabled(indices: indices, enabled: allDisabled)
                return .handled
            }
        case "d":
            if !indices.isEmpty { duplicateSteps(indices: indices); return .handled }
        case "c":
            if !indices.isEmpty { copyStepsToPasteboard(indices: indices); return .handled }
        case "x":
            if !indices.isEmpty { cutSteps(indices: indices); return .handled }
        case "v":
            if pasteStepsFromPasteboard(after: indices.max() ?? (currentSteps.count - 1)) {
                return .handled
            }
        case "e":
            if let idx = primarySelectedIndex { onEditStep(currentSteps[idx]); return .handled }
        default:
            if press.key == .upArrow, indices.count == 1, let idx = indices.first, idx > 0 {
                moveStep(from: idx, to: idx - 1)
                return .handled
            }
            if press.key == .downArrow, indices.count == 1, let idx = indices.first, idx + 1 < currentSteps.count {
                moveStep(from: idx, to: idx + 2)
                return .handled
            }
        }
        return .ignored
    }

    private func copyStepsToPasteboard(indices: [Int]) {
        let stepsToCopy = indices.compactMap { currentSteps.indices.contains($0) ? currentSteps[$0] : nil }
        guard !stepsToCopy.isEmpty else { return }
        let robin = RobinScriptCodec.serialize(steps: stepsToCopy)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(robin, forType: .string)
    }

    private func pasteboardHasRobinText() -> Bool {
        guard let str = NSPasteboard.general.string(forType: .string) else { return false }
        return !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @discardableResult
    private func pasteStepsFromPasteboard(after index: Int) -> Bool {
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let parsed = RobinScriptCodec.parseSteps(text)
        guard !parsed.isEmpty else { return false }
        let fresh = parsed.map { step -> FlowStep in
            var copy = step
            copy.id = UUID()
            return copy
        }
        onCommitUndoableChange()
        let target = max(0, min(index + 1, currentSteps.count))
        flow.subflows[currentSubflowIndex].steps.insert(contentsOf: fresh, at: target)
        selectedStepIds = Set(fresh.map(\.id))
        selectionAnchorIndex = target
        return true
    }

    private func cutSteps(indices: [Int]) {
        copyStepsToPasteboard(indices: indices)
        deleteSteps(indices: indices)
    }

    private func duplicateSteps(indices: [Int]) {
        guard let maxIdx = indices.max() else { return }
        let copies = indices.compactMap { idx -> FlowStep? in
            guard currentSteps.indices.contains(idx) else { return nil }
            var copy = currentSteps[idx]
            copy.id = UUID()
            return copy
        }
        guard !copies.isEmpty else { return }
        onCommitUndoableChange()
        let insertAt = min(maxIdx + 1, currentSteps.count)
        flow.subflows[currentSubflowIndex].steps.insert(contentsOf: copies, at: insertAt)
        selectedStepIds = Set(copies.map(\.id))
        selectionAnchorIndex = insertAt
    }

    private func setEnabled(indices: [Int], enabled: Bool) {
        onCommitUndoableChange()
        for idx in indices where flow.subflows[currentSubflowIndex].steps.indices.contains(idx) {
            flow.subflows[currentSubflowIndex].steps[idx].isEnabled = enabled
        }
    }

    private func deleteSteps(indices: [Int]) {
        let indexSet = IndexSet(indices.filter { currentSteps.indices.contains($0) })
        guard !indexSet.isEmpty else { return }
        onCommitUndoableChange()
        for idx in indexSet.reversed() {
            let removedId = flow.subflows[currentSubflowIndex].steps[idx].id
            collapsedBlockStarts.remove(removedId)
            flow.subflows[currentSubflowIndex].steps.remove(at: idx)
        }
        let remaining = flow.subflows[currentSubflowIndex].steps
        if remaining.isEmpty {
            selectedStepIds.removeAll()
            selectionAnchorIndex = nil
        } else {
            let nextIdx = min(indexSet.first ?? 0, remaining.count - 1)
            selectSingle(index: nextIdx)
        }
    }

    private func toggleBreakpoint(at index: Int) {
        guard currentSteps.indices.contains(index) else { return }
        onCommitUndoableChange()
        flow.subflows[currentSubflowIndex].steps[index].hasBreakpoint.toggle()
    }

    private func moveStep(from: Int, to: Int) {
        guard flow.subflows.indices.contains(currentSubflowIndex) else { return }
        onCommitUndoableChange()
        var arr = flow.subflows[currentSubflowIndex].steps
        guard from >= 0, from < arr.count else { return }
        let item = arr.remove(at: from)
        let target = to > from ? min(to - 1, arr.count) : max(0, min(to, arr.count))
        arr.insert(item, at: target)
        flow.subflows[currentSubflowIndex].steps = arr
        selectedStepIds = [item.id]
        selectionAnchorIndex = target
    }

    private func surround(indices: [Int], startId: String, endId: String) {
        guard let low = indices.min(), let high = indices.max(),
              let startDef = ActionCatalog.shared.action(id: startId),
              let endDef = ActionCatalog.shared.action(id: endId) else { return }
        onCommitUndoableChange()
        flow.subflows[currentSubflowIndex].steps.insert(endDef.makeDefaultStep(), at: high + 1)
        flow.subflows[currentSubflowIndex].steps.insert(startDef.makeDefaultStep(), at: low)
    }

    // MARK: - Subflow Refactoring Helpers

    private func nextSubflowName() -> String {
        var n = flow.subflows.count
        var candidate = "Subflow\(n)"
        while flow.subflows.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) {
            n += 1
            candidate = "Subflow\(n)"
        }
        return candidate
    }

    private func renameSubflowAndRefactorReferences(from oldName: String, to newName: String) {
        guard let idx = flow.subflows.firstIndex(where: { $0.name == oldName }) else { return }
        onCommitUndoableChange()
        flow.subflows[idx].name = newName
        for sIdx in flow.subflows.indices {
            for stIdx in flow.subflows[sIdx].steps.indices {
                var step = flow.subflows[sIdx].steps[stIdx]
                if step.actionId == "flow.run_subflow",
                   (step.parameters["SubflowName"] ?? "").caseInsensitiveCompare(oldName) == .orderedSame {
                    step.parameters["SubflowName"] = newName
                }
                if step.actionId == "flow.on_block_error",
                   (step.parameters["RunSubflow"] ?? "").caseInsensitiveCompare(oldName) == .orderedSame {
                    step.parameters["RunSubflow"] = newName
                }
                if step.onError.runSubflowName.caseInsensitiveCompare(oldName) == .orderedSame {
                    step.onError.runSubflowName = newName
                }
                for rIdx in step.onError.errorRules.indices {
                    if step.onError.errorRules[rIdx].runSubflowName.caseInsensitiveCompare(oldName) == .orderedSame {
                        step.onError.errorRules[rIdx].runSubflowName = newName
                    }
                }
                flow.subflows[sIdx].steps[stIdx] = step
            }
        }
        if activeSubflowName == oldName { activeSubflowName = newName }
    }

    private func countReferences(toSubflow name: String) -> Int {
        var count = 0
        for sub in flow.subflows where sub.name != name {
            for step in sub.steps {
                if step.actionId == "flow.run_subflow", (step.parameters["SubflowName"] ?? "").caseInsensitiveCompare(name) == .orderedSame {
                    count += 1
                }
                if step.actionId == "flow.on_block_error", (step.parameters["RunSubflow"] ?? "").caseInsensitiveCompare(name) == .orderedSame {
                    count += 1
                }
                if step.onError.runSubflowName.caseInsensitiveCompare(name) == .orderedSame {
                    count += 1
                }
                for rule in step.onError.errorRules where rule.runSubflowName.caseInsensitiveCompare(name) == .orderedSame {
                    count += 1
                }
            }
        }
        return count
    }

    private func performDeleteSubflow(_ sub: Subflow) {
        onCommitUndoableChange()
        flow.subflows.removeAll { $0.id == sub.id }
        if activeSubflowName == sub.name { activeSubflowName = "Main" }
    }

    private func buildIssuesByStep() -> [UUID: [FlowValidationIssue]] {
        var map: [UUID: [FlowValidationIssue]] = [:]
        for issue in validationIssues where issue.subflowName == activeSubflowName {
            if let sid = issue.stepId {
                map[sid, default: []].append(issue)
            }
        }
        return map
    }

    private func rowBackground(isExecuting: Bool, isSelected: Bool) -> Color {
        if isExecuting { return PADTheme.runningHighlight }
        if isSelected { return PADTheme.brandBlue.opacity(0.12) }
        return Color.clear
    }
}

private struct SubflowRenameItem: Identifiable {
    var id: String { name }
    let name: String
}
