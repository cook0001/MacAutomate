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

import Foundation

public final class ActionCatalog: @unchecked Sendable {
    public static let shared = ActionCatalog()

    public let allActions: [ActionDefinition]
    public let actionsById: [String: ActionDefinition]
    public let actionsByCategory: [ActionCategory: [ActionDefinition]]

    private init() {
        let combined = Self.coreFlowActions + Self.systemFileUIActions + Self.dataAppActions + Self.macOSAndExtendedActions
        self.allActions = combined
        var byId: [String: ActionDefinition] = [:]
        var byCat: [ActionCategory: [ActionDefinition]] = [:]
        for action in combined {
            byId[action.id] = action
            byCat[action.category, default: []].append(action)
        }
        self.actionsById = byId
        self.actionsByCategory = byCat
    }

    public func action(id: String) -> ActionDefinition? {
        actionsById[id]
    }

    public func actions(for category: ActionCategory) -> [ActionDefinition] {
        actionsByCategory[category] ?? []
    }

    public func search(_ query: String) -> [ActionDefinition] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return allActions }
        return allActions.filter { action in
            action.name.localizedCaseInsensitiveContains(q)
                || action.category.rawValue.localizedCaseInsensitiveContains(q)
                || action.summary.localizedCaseInsensitiveContains(q)
                || action.robinSymbol.localizedCaseInsensitiveContains(q)
                || action.keywords.contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }
}

// MARK: - Concise Catalog Builder Helpers

let comparisonOperators: [DropdownOption] = [
    DropdownOption("Equal to (=)"),
    DropdownOption("Not equal to (<>)"),
    DropdownOption("Greater than (>)"),
    DropdownOption("Greater than or equal to (>=)"),
    DropdownOption("Less than (<)"),
    DropdownOption("Less than or equal to (<=)"),
    DropdownOption("Contains"),
    DropdownOption("Does not contain"),
    DropdownOption("Starts with"),
    DropdownOption("Does not start with"),
    DropdownOption("Ends with"),
    DropdownOption("Does not end with"),
    DropdownOption("Is empty"),
    DropdownOption("Is not empty"),
    DropdownOption("Regex match")
]

let binaryComparisonOperatorValues: [String] = comparisonOperators
    .map(\.value)
    .filter { $0 != "Is empty" && $0 != "Is not empty" }

func p(
    _ key: String,
    _ label: String,
    _ kind: ParameterKind = .expression,
    default def: String = "",
    req: Bool = false,
    placeholder: String = "",
    help: String = "",
    when: ParameterCondition? = nil,
    group: String? = nil
) -> ActionParameterSpec {
    ActionParameterSpec(
        key: key,
        label: label,
        kind: kind,
        defaultValue: def,
        isRequired: req,
        placeholder: placeholder,
        helpText: help,
        visibleWhen: when,
        group: group
    )
}

func out(
    _ key: String,
    _ defVar: String,
    _ type: PADVariableType = .text,
    _ desc: String = "",
    enabled: Bool = true
) -> ActionOutputSpec {
    ActionOutputSpec(key: key, defaultVarName: defVar, type: type, description: desc, enabledByDefault: enabled)
}

func act(
    _ id: String,
    _ name: String,
    _ robin: String,
    _ cat: ActionCategory,
    _ summary: String,
    params: [ActionParameterSpec] = [],
    outputs: [ActionOutputSpec] = [],
    role: BlockRole = .none,
    endId: String? = nil,
    mids: [String] = [],
    onError: Bool = true,
    keys: [String] = []
) -> ActionDefinition {
    ActionDefinition(
        id: id,
        name: name,
        robinSymbol: robin,
        category: cat,
        summary: summary,
        parameters: params,
        outputs: outputs,
        blockRole: role,
        autoInsertEndActionId: endId,
        autoInsertMidActionIds: mids,
        supportsOnError: onError,
        keywords: keys
    )
}
