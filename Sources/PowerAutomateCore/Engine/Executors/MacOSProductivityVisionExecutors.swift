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

import EventKit
import Foundation
import Speech

extension ActionExecutorRegistry {
    func registerMacOSProductivityAndVision() {
        // MARK: Apple Calendar & Reminders (EventKit)
        register("macos.create_calendar_event") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let startStr = try ctx.evalString(step, "StartDateTime")
            let durationMin = max(1.0, try ctx.evalDouble(step, "DurationMinutes"))
            let location = try ctx.evalString(step, "Location")
            let notes = try ctx.evalString(step, "Notes")
            let calendarName = try ctx.evalString(step, "CalendarName")

            let store = EKEventStore()
            guard try await store.requestFullAccessToEvents() else {
                throw FlowRuntimeError("Calendar permission denied. Allow Mac Automate in System Settings > Privacy & Security > Calendars.", actionName: "Create Calendar event")
            }

            let startDate = Self.parseFlexibleDate(startStr) ?? Date()
            let endDate = startDate.addingTimeInterval(durationMin * 60)

            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = startDate
            event.endDate = endDate
            if !location.isEmpty { event.location = location }
            if !notes.isEmpty { event.notes = notes }

            if !calendarName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let matching = store.calendars(for: .event).first(where: { $0.title.caseInsensitiveCompare(calendarName) == .orderedSame }) {
                event.calendar = matching
            } else {
                event.calendar = store.defaultCalendarForNewEvents
            }

            try store.save(event, span: .thisEvent)
            ctx.setOutput(step, key: "EventId", value: .text(event.eventIdentifier ?? ""))
        }

        register("macos.list_calendar_events") { step, ctx in
            let daysAhead = max(1, try ctx.evalInt(step, "DaysAhead"))
            let calendarFilter = try ctx.evalString(step, "CalendarName").trimmingCharacters(in: .whitespacesAndNewlines)

            let store = EKEventStore()
            guard try await store.requestFullAccessToEvents() else {
                throw FlowRuntimeError("Calendar permission denied. Allow Mac Automate in System Settings > Privacy & Security > Calendars.", actionName: "List Calendar events")
            }

            let start = Calendar.current.startOfDay(for: Date())
            let end = Calendar.current.date(byAdding: .day, value: daysAhead, to: start) ?? start.addingTimeInterval(TimeInterval(daysAhead) * 86_400)
            let calendars: [EKCalendar]? = calendarFilter.isEmpty
                ? nil
                : store.calendars(for: .event).filter { $0.title.localizedCaseInsensitiveContains(calendarFilter) }

            let pred = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
            let iso = ISO8601DateFormatter()
            let rows = store.events(matching: pred).map { ev in
                [
                    PADValue.text(ev.eventIdentifier ?? ""),
                    .text(ev.title ?? ""),
                    .text(iso.string(from: ev.startDate)),
                    .text(iso.string(from: ev.endDate)),
                    .text(ev.location ?? ""),
                    .text(ev.calendar.title)
                ]
            }
            let table = PADDataTable(columns: ["EventId", "Title", "Start", "End", "Location", "Calendar"], rows: rows)
            ctx.setOutput(step, key: "CalendarEvents", value: .dataTable(table))
        }

        register("macos.create_reminder") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let notes = try ctx.evalString(step, "Notes")
            let dueStr = try ctx.evalString(step, "DueDateTime")
            let listName = try ctx.evalString(step, "ListName").trimmingCharacters(in: .whitespacesAndNewlines)

            let store = EKEventStore()
            guard try await store.requestFullAccessToReminders() else {
                throw FlowRuntimeError("Reminders permission denied. Allow Mac Automate in System Settings > Privacy & Security > Reminders.", actionName: "Create Reminder")
            }

            let reminder = EKReminder(eventStore: store)
            reminder.title = title
            if !notes.isEmpty { reminder.notes = notes }
            if let dueDate = Self.parseFlexibleDate(dueStr) {
                reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
            }
            if !listName.isEmpty,
               let cal = store.calendars(for: .reminder).first(where: { $0.title.caseInsensitiveCompare(listName) == .orderedSame }) {
                reminder.calendar = cal
            } else {
                reminder.calendar = store.defaultCalendarForNewReminders()
            }

            try store.save(reminder, commit: true)
            ctx.setOutput(step, key: "ReminderId", value: .text(reminder.calendarItemIdentifier))
        }

        register("macos.list_reminders") { step, ctx in
            let includeCompleted = try ctx.evalBool(step, "IncludeCompleted")
            let listFilter = try ctx.evalString(step, "ListName").trimmingCharacters(in: .whitespacesAndNewlines)

            let store = EKEventStore()
            guard try await store.requestFullAccessToReminders() else {
                throw FlowRuntimeError("Reminders permission denied. Allow Mac Automate in System Settings > Privacy & Security > Reminders.", actionName: "List Reminders")
            }

            let cals: [EKCalendar]? = listFilter.isEmpty
                ? nil
                : store.calendars(for: .reminder).filter { $0.title.localizedCaseInsensitiveContains(listFilter) }
            let pred = includeCompleted
                ? store.predicateForReminders(in: cals)
                : store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: cals)

            let reminders: [EKReminder] = await withCheckedContinuation { cont in
                store.fetchReminders(matching: pred) { items in
                    cont.resume(returning: items ?? [])
                }
            }

            let iso = ISO8601DateFormatter()
            let rows = reminders.map { r in
                let due = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }.map { iso.string(from: $0) } ?? ""
                return [
                    PADValue.text(r.calendarItemIdentifier),
                    .text(r.title ?? ""),
                    .boolean(r.isCompleted),
                    .text(due),
                    .text(r.calendar.title)
                ]
            }
            let table = PADDataTable(columns: ["ReminderId", "Title", "IsCompleted", "DueDate", "List"], rows: rows)
            ctx.setOutput(step, key: "Reminders", value: .dataTable(table))
        }

        // MARK: Apple Notes & Messages
        register("macos.create_note") { step, ctx in
            let title = try ctx.evalString(step, "Title")
            let body = try ctx.evalString(step, "Body")
            let folder = try ctx.evalString(step, "Folder").trimmingCharacters(in: .whitespacesAndNewlines)
            let htmlEscapedBody = Self.htmlEscape(body).replacingOccurrences(of: "\n", with: "<br>")
            let html = title.isEmpty ? htmlEscapedBody : "<h1>\(Self.htmlEscape(title))</h1><p>\(htmlEscapedBody)</p>"

            let targetFolder = folder.isEmpty ? "Notes" : folder
            let script = """
            on run argv
                set folderName to item 1 of argv
                set htmlBody to item 2 of argv
                tell application "Notes"
                    set targetFolder to first folder whose name is folderName
                    make new note at targetFolder with properties {body:htmlBody}
                end tell
            end run
            """
            let res = try await ProcessRunner.runAppleScript(script, arguments: [targetFolder, html])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to create note in Notes app" : res.stderr, actionName: "Create Apple Note")
            }
        }

        register("macos.search_notes") { step, ctx in
            let query = try ctx.evalString(step, "Query")
            let maxResults = max(1, try ctx.evalInt(step, "MaxResults"))
            let script = """
            on run argv
                set queryText to item 1 of argv
                set maxHits to (item 2 of argv) as integer
                tell application "Notes"
                    set outLines to {}
                    set hitCount to 0
                    repeat with n in notes
                        set nName to (name of n as string)
                        set nPlain to (plaintext of n as string)
                        if queryText is "" or nName contains queryText or nPlain contains queryText then
                            set cleanBody to my replaceText(nPlain, return, " ")
                            set end of outLines to nName & tab & (modification date of n as string) & tab & (text 1 thru (my minLen(length of cleanBody, 240)) of cleanBody)
                            set hitCount to hitCount + 1
                            if hitCount >= maxHits then exit repeat
                        end if
                    end repeat
                    set AppleScript's text item delimiters to linefeed
                    return outLines as string
                end tell
            end run
            on minLen(a, b)
                if a < b then return a
                return b
            end minLen
            on replaceText(src, findStr, repStr)
                set AppleScript's text item delimiters to findStr
                set parts to text items of src
                set AppleScript's text item delimiters to repStr
                return parts as string
            end replaceText
            """
            let res = try await ProcessRunner.runAppleScript(script, arguments: [query, String(maxResults)])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to search Notes" : res.stderr, actionName: "Search Apple Notes")
            }
            var rows: [[PADValue]] = []
            for line in res.stdout.components(separatedBy: .newlines) where !line.isEmpty {
                let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                rows.append([
                    .text(cols.indices.contains(0) ? cols[0] : ""),
                    .text(cols.indices.contains(1) ? cols[1] : ""),
                    .text(cols.indices.contains(2) ? cols[2] : "")
                ])
            }
            ctx.setOutput(step, key: "Notes", value: .dataTable(PADDataTable(columns: ["Title", "ModifiedDate", "Preview"], rows: rows)))
        }

        register("macos.send_imessage") { step, ctx in
            let recipient = try ctx.evalString(step, "Recipient").trimmingCharacters(in: .whitespacesAndNewlines)
            let message = try ctx.evalString(step, "Message")
            guard !recipient.isEmpty else {
                throw FlowRuntimeError("Recipient phone number or Apple ID email is required", actionName: "Send iMessage")
            }
            let script = """
            on run argv
                set recip to item 1 of argv
                set msgText to item 2 of argv
                tell application "Messages"
                    set targetService to 1st account whose service type = iMessage
                    set targetBuddy to participant recip of targetService
                    send msgText to targetBuddy
                end tell
            end run
            """
            let res = try await ProcessRunner.runAppleScript(script, arguments: [recipient, message])
            if res.exitCode != 0 {
                throw FlowRuntimeError(res.stderr.isEmpty ? "Failed to send iMessage" : res.stderr, actionName: "Send iMessage")
            }
        }

        // MARK: Vision Region OCR, Barcodes/QR, & Audio Speech Transcription
        register("ocr.extract_region") { step, ctx in
            let x = try ctx.evalDouble(step, "RegionX")
            let y = try ctx.evalDouble(step, "RegionY")
            let w = max(1, try ctx.evalDouble(step, "RegionWidth"))
            let h = max(1, try ctx.evalDouble(step, "RegionHeight"))
            let accurate = (try ctx.evalString(step, "RecognitionLevel")) != "Fast"
            let snap = try await OCRAndVisionService.captureScreenPNGAsync(region: CGRect(x: x, y: y, width: w, height: h))
            let result = try OCRAndVisionService.recognizeText(in: snap.data, accurate: accurate)
            ctx.setOutput(step, key: "OCRText", value: .text(result.fullText))
        }

        register("ocr.scan_barcodes") { step, ctx in
            let src = try ctx.evalString(step, "Source")
            let data: Data
            if src == "Image file on disk" {
                let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
                data = try Data(contentsOf: URL(fileURLWithPath: path))
            } else if src == "Captured image asset" {
                data = try ctx.resolveImageAsset(step).pngData
            } else {
                data = try await OCRAndVisionService.captureScreenPNGAsync().data
            }
            let hits = try OCRAndVisionService.detectBarcodes(in: data)
            let rows = hits.map { [PADValue.text($0.payload), .text($0.symbology)] }
            ctx.setOutput(step, key: "Barcodes", value: .dataTable(PADDataTable(columns: ["Payload", "Symbology"], rows: rows)))
            ctx.setOutput(step, key: "FirstPayload", value: .text(hits.first?.payload ?? ""))
        }

        register("macos.transcribe_audio") { step, ctx in
            let path = ProcessRunner.expandPath(try ctx.evalString(step, "FilePath"))
            let localeId = try ctx.evalString(step, "Locale").trimmingCharacters(in: .whitespacesAndNewlines)
            let onDeviceOnly = try ctx.evalBool(step, "OnDeviceOnly")
            let audioURL = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: audioURL.path) else {
                throw FlowRuntimeError("Audio file not found: \(audioURL.path)", actionName: "Transcribe audio file")
            }

            let auth = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
                SFSpeechRecognizer.requestAuthorization { status in
                    cont.resume(returning: status)
                }
            }
            guard auth == .authorized else {
                throw FlowRuntimeError("Speech Recognition permission is required (System Settings > Privacy & Security > Speech Recognition)", actionName: "Transcribe audio file")
            }

            let locale = localeId.isEmpty ? Locale.current : Locale(identifier: localeId)
            guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
                throw FlowRuntimeError("Speech recognizer unavailable for locale '\(locale.identifier)'", actionName: "Transcribe audio file")
            }

            let request = SFSpeechURLRecognitionRequest(url: audioURL)
            request.shouldReportPartialResults = false
            if onDeviceOnly {
                request.requiresOnDeviceRecognition = true
            }

            final class SpeechTaskBox: @unchecked Sendable {
                let lock = NSLock()
                var task: SFSpeechRecognitionTask?
                var resumed = false
                var continuation: CheckedContinuation<String, Error>?

                func cancel() {
                    lock.lock()
                    let t = task
                    let cont = resumed ? nil : continuation
                    resumed = true
                    continuation = nil
                    lock.unlock()
                    t?.cancel()
                    cont?.resume(throwing: CancellationError())
                }
            }

            let box = SpeechTaskBox()
            let transcript: String = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { cont in
                    box.lock.lock()
                    if box.resumed {
                        box.lock.unlock()
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    box.continuation = cont
                    box.task = recognizer.recognitionTask(with: request) { result, error in
                        box.lock.lock()
                        guard !box.resumed else {
                            box.lock.unlock()
                            return
                        }
                        if let error {
                            box.resumed = true
                            let c = box.continuation
                            box.continuation = nil
                            box.lock.unlock()
                            c?.resume(throwing: error)
                            return
                        }
                        if let result, result.isFinal {
                            box.resumed = true
                            let c = box.continuation
                            box.continuation = nil
                            box.lock.unlock()
                            c?.resume(returning: result.bestTranscription.formattedString)
                            return
                        }
                        box.lock.unlock()
                    }
                    box.lock.unlock()
                }
            } onCancel: {
                box.cancel()
            }
            ctx.setOutput(step, key: "Transcript", value: .text(transcript))
        }
    }

    private static func parseFlexibleDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: trimmed) { return d }
        for fmt in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd", "MM/dd/yyyy HH:mm", "MM/dd/yyyy"] {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = fmt
            if let d = df.date(from: trimmed) { return d }
        }
        return nil
    }

    private static func htmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
