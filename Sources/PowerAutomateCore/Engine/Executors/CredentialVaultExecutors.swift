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

extension ActionExecutorRegistry {
    func registerCredentialVault() {
        register("vault.get_credential") { step, ctx in
            let name = try ctx.evalString(step, "CredentialName").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                throw FlowRuntimeError("Credential name is required", actionName: "Get credential from Vault")
            }
            guard let cred = KeychainVaultService.load(named: name) else {
                throw FlowRuntimeError("Credential '\(name)' not found in Keychain Vault", actionName: "Get credential from Vault")
            }
            ctx.setOutput(step, key: "Username", value: .text(cred.username))
            ctx.setOutput(step, key: "Password", value: .text(cred.password), markSensitive: true)
            ctx.setOutput(step, key: "Credential", value: .object([
                "Name": .text(cred.name),
                "Username": .text(cred.username),
                "Password": .text(cred.password),
                "Notes": .text(cred.notes)
            ]), markSensitive: true)
        }

        register("vault.save_credential") { step, ctx in
            let name = try ctx.evalString(step, "CredentialName")
            let username = try ctx.evalString(step, "Username")
            let password = try ctx.evalString(step, "Password")
            let notes = try ctx.evalString(step, "Notes")
            try KeychainVaultService.save(VaultCredential(name: name, username: username, password: password, notes: notes))
        }

        register("vault.delete_credential") { step, ctx in
            let name = try ctx.evalString(step, "CredentialName")
            KeychainVaultService.delete(named: name)
        }

        register("vault.list_credentials") { step, ctx in
            let names = KeychainVaultService.listCredentials().map { PADValue.text($0.name) }
            ctx.setOutput(step, key: "CredentialNames", value: .list(names))
        }
    }
}
