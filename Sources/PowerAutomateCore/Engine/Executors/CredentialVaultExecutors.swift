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
