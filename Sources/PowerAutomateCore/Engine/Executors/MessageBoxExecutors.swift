import Foundation
import UserNotifications

extension ActionExecutorRegistry {
    func registerMessageBoxes() {
        register("message.display") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let msg = try ctx.evalString(step, "Message")
            let icon = try ctx.evalString(step, "Icon")
            let buttons = try ctx.evalString(step, "Buttons")
            guard let presenter = ctx.dialogPresenter else {
                ctx.log(.info, "[\(title)] \(msg)")
                ctx.setOutput(step, key: "ButtonPressed", value: .text("OK"))
                return
            }
            let resp = await presenter.presentDialog(DialogRequest(kind: .message(title: title, message: msg, icon: icon, buttons: buttons)))
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }

        register("message.input") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let msg = try ctx.evalString(step, "Message")
            let def = try ctx.evalString(step, "DefaultValue")
            let inputType = try ctx.evalString(step, "InputType")
            guard let presenter = ctx.dialogPresenter else {
                ctx.setOutput(step, key: "UserInput", value: .text(def))
                ctx.setOutput(step, key: "ButtonPressed", value: .text("OK"))
                return
            }
            let resp = await presenter.presentDialog(DialogRequest(kind: .input(title: title, message: msg, defaultValue: def, inputType: inputType)))
            ctx.setOutput(step, key: "UserInput", value: resp.value)
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }

        register("message.select_date") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let msg = try ctx.evalString(step, "Message")
            let includeTime = try ctx.evalBool(step, "IncludeTime")
            guard let presenter = ctx.dialogPresenter else {
                ctx.setOutput(step, key: "SelectedDate", value: .date(Date()))
                ctx.setOutput(step, key: "ButtonPressed", value: .text("OK"))
                return
            }
            let resp = await presenter.presentDialog(DialogRequest(kind: .selectDate(title: title, message: msg, includeTime: includeTime)))
            ctx.setOutput(step, key: "SelectedDate", value: resp.value)
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }

        register("message.select_list") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let msg = try ctx.evalString(step, "Message")
            let val = try ctx.evalValue(step, "List")
            let allowMulti = try ctx.evalBool(step, "AllowMultiple")
            let items: [String]
            if case .list(let l) = val {
                items = l.map(\.asString)
            } else {
                items = val.asString.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            }
            guard let presenter = ctx.dialogPresenter else {
                ctx.setOutput(step, key: "SelectedItem", value: .text(items.first ?? ""))
                ctx.setOutput(step, key: "ButtonPressed", value: .text("OK"))
                return
            }
            let resp = await presenter.presentDialog(DialogRequest(kind: .selectFromList(title: title, message: msg, items: items, allowMultiple: allowMulti)))
            ctx.setOutput(step, key: "SelectedItem", value: resp.value)
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }

        register("message.select_file") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let initial = try ctx.evalString(step, "InitialFolder")
            let exts = try ctx.evalString(step, "AllowedExtensions").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let allowMulti = try ctx.evalBool(step, "AllowMultiple")
            guard let presenter = ctx.dialogPresenter else {
                ctx.setOutput(step, key: "SelectedFile", value: .text(""))
                ctx.setOutput(step, key: "ButtonPressed", value: .text("Cancel"))
                return
            }
            let resp = await presenter.presentDialog(DialogRequest(kind: .selectFile(title: title, initialFolder: initial, allowedExtensions: exts, allowMultiple: allowMulti)))
            ctx.setOutput(step, key: "SelectedFile", value: resp.value)
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }

        register("message.select_folder") { step, ctx in
            let desc = try ctx.evalString(step, "Description")
            let initial = try ctx.evalString(step, "InitialFolder")
            guard let presenter = ctx.dialogPresenter else {
                ctx.setOutput(step, key: "SelectedFolder", value: .text(""))
                ctx.setOutput(step, key: "ButtonPressed", value: .text("Cancel"))
                return
            }
            let resp = await presenter.presentDialog(DialogRequest(kind: .selectFolder(description: desc, initialFolder: initial)))
            ctx.setOutput(step, key: "SelectedFolder", value: resp.value)
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }

        register("message.notification") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let subtitle = try ctx.evalString(step, "Subtitle")
            let body = try ctx.evalString(step, "Body")
            let hasAppBundle = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
            if hasAppBundle {
                let content = UNMutableNotificationContent()
                content.title = title
                if !subtitle.isEmpty { content.subtitle = subtitle }
                content.body = body
                content.sound = .default
                let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
                do {
                    try await UNUserNotificationCenter.current().add(req)
                    return
                } catch {
                    // Fall through to osascript notification.
                }
            }
            let script = """
            on run argv
                set notifBody to item 1 of argv
                set notifTitle to item 2 of argv
                set notifSub to item 3 of argv
                if notifSub is "" then
                    display notification notifBody with title notifTitle
                else
                    display notification notifBody with title notifTitle subtitle notifSub
                end if
            end run
            """
            let res = try await ProcessRunner.runAppleScript(script, arguments: [body, title, subtitle])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Notification failed" : res.stderr, actionName: "Show notification")
            }
        }

        register("message.custom_form") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let msg = try ctx.evalString(step, "Message")
            let rawJSON = try ctx.evalString(step, "FieldsJSON")
            let submitLabel = try ctx.evalString(step, "SubmitLabel")
            let effectiveSubmit = submitLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Submit" : submitLabel

            guard let data = rawJSON.data(using: .utf8),
                  let fields = try? JSONDecoder().decode([CustomFormFieldSpec].self, from: data),
                  !fields.isEmpty else {
                throw FlowRuntimeError("FieldsJSON must be a non-empty JSON array of field objects with 'key'", actionName: "Display custom form")
            }

            guard let presenter = ctx.dialogPresenter else {
                ctx.setOutput(step, key: "CustomFormData", value: .object(CustomFormFieldSpec.defaultValues(for: fields)))
                ctx.setOutput(step, key: "ButtonPressed", value: .text(effectiveSubmit))
                return
            }

            let resp = await presenter.presentDialog(DialogRequest(kind: .customForm(
                title: title,
                message: msg,
                fields: fields,
                submitLabel: effectiveSubmit
            )))
            ctx.setOutput(step, key: "CustomFormData", value: resp.value)
            ctx.setOutput(step, key: "ButtonPressed", value: .text(resp.buttonPressed))
        }
    }
}
