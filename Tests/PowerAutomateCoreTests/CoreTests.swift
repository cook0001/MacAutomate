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
import Carbon.HIToolbox
import CoreImage
import Foundation
import PDFKit
import Testing
@testable import PowerAutomateCore

@Suite("PowerAutomateCore Engine & Catalog Tests")
struct CoreTests {
    @Test func catalogCompletenessCheck() {
        let structuralIds: Set<String> = [
            "conditionals.if", "conditionals.else_if", "conditionals.else", "conditionals.end",
            "conditionals.switch", "conditionals.case", "conditionals.default_case", "conditionals.end_switch",
            "conditionals.if_file_exists", "conditionals.if_folder_exists", "conditionals.if_process",
            "conditionals.if_window", "conditionals.if_ui_element", "conditionals.if_image", "conditionals.if_text_on_screen",
            "conditionals.if_web_page_contains",
            "loops.loop", "loops.loop_condition", "loops.for_each", "loops.next", "loops.exit", "loops.end",
            "flow.comment", "flow.label", "flow.goto", "flow.run_subflow", "flow.exit_subflow",
            "flow.wait", "flow.stop", "flow.on_block_error", "flow.end_block_error", "flow.get_last_error",
            "flow.region", "flow.end_region", "runflow.desktop_flow"
        ]
        for action in ActionCatalog.shared.allActions {
            let hasHandler = structuralIds.contains(action.id) || ActionExecutorRegistry.shared.handler(for: action.id) != nil
            #expect(hasHandler, "Missing executor for action \(action.id)")
        }
        #expect(ActionCatalog.shared.allActions.count >= 120)
    }

    @Test func expressionEvaluatorAndTypedPreservation() throws {
        let dt = PADDataTable(columns: ["Item", "Price"], rows: [[.text("Book"), .number(12.5)]])
        let scope = VariableScope(initial: [
            "Counter": .number(4),
            "Name": .text("  macOS  "),
            "Items": .list([.text("alpha"), .text("beta")]),
            "Orders": .dataTable(dt)
        ])

        #expect(try ExpressionEvaluator.evaluateParameter("%Counter * 2 + 1%", scope: scope) == .number(9))
        #expect(try ExpressionEvaluator.evaluateString("Hello %Name.Trimmed.ToUpper%!", scope: scope) == "Hello MACOS!")
        #expect(try ExpressionEvaluator.evaluateString("Literal %% sign", scope: scope) == "Literal % sign")
        #expect(try ExpressionEvaluator.evaluateString("Charge: %Counter%% (Name: %Name.Trimmed%)", scope: scope) == "Charge: 4% (Name: macOS)")
        #expect(try ExpressionEvaluator.evaluateParameter("%Items.Count%", scope: scope) == .number(2))
        #expect(try ExpressionEvaluator.evaluateParameter("%Items[1]%", scope: scope) == .text("beta"))
        #expect(try ExpressionEvaluator.evaluateParameter("%Orders[0]['Item']%", scope: scope) == .text("Book"))
        #expect(try ExpressionEvaluator.evaluateParameter("%Orders.RowsCount%", scope: scope) == .number(1))
        #expect(try ExpressionEvaluator.evaluateCondition(lhsRaw: "%Counter%", op: "Greater than (>)", rhsRaw: "3", scope: scope))
    }

    @Test @MainActor func conditionalsBranchesAndEmptyTrueBranch() async throws {
        // Test If (True, empty body) -> Else -> End skips Else cleanly, and Else if selects exact branch
        let flow = FlowDocument(name: "BranchTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "variables.set", parameters: ["Value": "2"], outputVariables: ["Variable": "Code"]),
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%Code%", "Operator": "Equal to (=)", "SecondOperand": "1"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "Branch1"], outputVariables: ["Variable": "Picked"]),
                FlowStep(actionId: "conditionals.else_if", parameters: ["FirstOperand": "%Code%", "Operator": "Equal to (=)", "SecondOperand": "2"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "Branch2"], outputVariables: ["Variable": "Picked"]),
                FlowStep(actionId: "conditionals.else"),
                FlowStep(actionId: "variables.set", parameters: ["Value": "BranchElse"], outputVariables: ["Variable": "Picked"]),
                FlowStep(actionId: "conditionals.end"),
                // Empty true branch test
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "1", "Operator": "Equal to (=)", "SecondOperand": "1"]),
                FlowStep(actionId: "conditionals.else"),
                FlowStep(actionId: "variables.set", parameters: ["Value": "ShouldNotRun"], outputVariables: ["Variable": "EmptyFlag"]),
                FlowStep(actionId: "conditionals.end")
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Picked", direction: .output),
            FlowVariableDeclaration(name: "EmptyFlag", direction: .output, defaultValue: "Clean")
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Picked"] == "Branch2")
        #expect(record.outputSnapshot["EmptyFlag"] == "Clean")
    }

    @Test @MainActor func switchLoopsAndSubflows() async throws {
        let flow = FlowDocument(name: "LoopSwitchSubflow", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "variables.set", parameters: ["Value": "0"], outputVariables: ["Variable": "Total"]),
                FlowStep(actionId: "loops.loop", parameters: ["StartIndex": "1", "EndIndex": "6", "Increment": "1"], outputVariables: ["LoopIndex": "i"]),
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%i%", "Operator": "Equal to (=)", "SecondOperand": "3"]),
                FlowStep(actionId: "loops.next"),
                FlowStep(actionId: "conditionals.end"),
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%i%", "Operator": "Equal to (=)", "SecondOperand": "5"]),
                FlowStep(actionId: "loops.exit"),
                FlowStep(actionId: "conditionals.end"),
                FlowStep(actionId: "variables.increase", parameters: ["VariableName": "Total", "Value": "%i%"]),
                FlowStep(actionId: "loops.end"),
                FlowStep(actionId: "flow.run_subflow", parameters: ["SubflowName": "Classify"])
            ]),
            Subflow(name: "Classify", steps: [
                FlowStep(actionId: "conditionals.switch", parameters: ["ValueToCheck": "%Total%"]),
                FlowStep(actionId: "conditionals.case", parameters: ["Operator": "Equal to (=)", "Value": "7"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "MatchedSeven"], outputVariables: ["Variable": "Label"]),
                FlowStep(actionId: "conditionals.default_case"),
                FlowStep(actionId: "variables.set", parameters: ["Value": "Other"], outputVariables: ["Variable": "Label"]),
                FlowStep(actionId: "conditionals.end_switch")
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Total", direction: .output),
            FlowVariableDeclaration(name: "Label", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        // i=1,2 (skip 3), 4, exit at 5 => Total = 1+2+4 = 7
        #expect(record.outputSnapshot["Total"] == "7")
        #expect(record.outputSnapshot["Label"] == "MatchedSeven")
    }

    @Test @MainActor func onBlockErrorAndStepErrorHandling() async throws {
        let flow = FlowDocument(name: "ErrorHandling", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "flow.on_block_error", parameters: ["Name": "CatchBlock", "Behavior": "Continue flow run"]),
                FlowStep(actionId: "text.to_number", parameters: ["Text": "not_a_number"], outputVariables: ["Number": "BadNum"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "Unreached"], outputVariables: ["Variable": "InsideAfterErr"]),
                FlowStep(actionId: "flow.end_block_error"),
                FlowStep(actionId: "flow.get_last_error", outputVariables: ["LastError": "ErrObj"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "%ErrObj.ActionName%"], outputVariables: ["Variable": "FailedAction"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "InsideAfterErr", direction: .output, defaultValue: "Skipped"),
            FlowVariableDeclaration(name: "FailedAction", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["InsideAfterErr"] == "Skipped")
        #expect(record.outputSnapshot["FailedAction"] == "Convert text to number")
    }

    @Test @MainActor func fileCSVExcelXLSXCryptoXMLAndPDF() async throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let xlsxPath = tmp.appendingPathComponent("report.xlsx").path
        let zipPath = tmp.appendingPathComponent("bundle.zip").path
        let unzipDir = tmp.appendingPathComponent("unzipped").path
        let xmlPath = tmp.appendingPathComponent("data.xml").path

        let flow = FlowDocument(name: "FullPipelineTest", subflows: [
            Subflow(name: "Main", steps: [
                // Crypto round-trip
                FlowStep(actionId: "crypto.encrypt_text", parameters: ["Text": "TopSecret42", "Key": "MyPass!"], outputVariables: ["EncryptedText": "Cipher"]),
                FlowStep(actionId: "crypto.decrypt_text", parameters: ["EncryptedText": "%Cipher%", "Key": "MyPass!"], outputVariables: ["DecryptedText": "Plain"]),
                FlowStep(actionId: "crypto.hash_text", parameters: ["Algorithm": "SHA256", "Text": "abc"], outputVariables: ["HashedText": "ShaHex"]),

                // XML read/XPath
                FlowStep(actionId: "xml.set_value", parameters: ["XmlDocument": "<root><item id=\"1\">Alpha</item><item id=\"2\">Beta</item></root>", "XPath": "//item[@id='2']", "Value": "Gamma"], outputVariables: ["UpdatedXml": "XmlDoc"]),
                FlowStep(actionId: "xml.write_file", parameters: ["XmlDocument": "%XmlDoc%", "FilePath": xmlPath]),
                FlowStep(actionId: "xml.get_value", parameters: ["XmlDocument": "%XmlDoc%", "XPath": "//item[@id='2']"], outputVariables: ["ElementValue": "XmlVal"]),

                // Excel OOXML .xlsx round-trip
                FlowStep(actionId: "variables.create_datatable", parameters: ["Columns": "Name,Score", "RowsJSON": "[[\"Ada\", 98], [\"Linus\", 95]]"], outputVariables: ["DataTable": "Tbl"]),
                FlowStep(actionId: "excel.launch", parameters: ["LaunchMode": "With a blank document"], outputVariables: ["ExcelInstance": "XL"]),
                FlowStep(actionId: "excel.write", parameters: ["ExcelInstance": "%XL%", "ValueToWrite": "Name", "Column": "A", "Row": "1"]),
                FlowStep(actionId: "excel.write", parameters: ["ExcelInstance": "%XL%", "ValueToWrite": "Score", "Column": "B", "Row": "1"]),
                FlowStep(actionId: "excel.write", parameters: ["ExcelInstance": "%XL%", "ValueToWrite": "%Tbl%", "Column": "1", "Row": "2"]),
                FlowStep(actionId: "excel.save", parameters: ["ExcelInstance": "%XL%", "SaveMode": "Save document as", "DocumentPath": xlsxPath]),
                FlowStep(actionId: "excel.close", parameters: ["ExcelInstance": "%XL%", "BeforeClosing": "Do not save document"]),

                FlowStep(actionId: "excel.launch", parameters: ["LaunchMode": "And open the following document", "DocumentPath": xlsxPath], outputVariables: ["ExcelInstance": "XL2"]),
                FlowStep(actionId: "excel.read", parameters: ["ExcelInstance": "%XL2%", "RetrieveMode": "All available values from worksheet", "FirstLineHeaders": "True"], outputVariables: ["ExcelData": "ReadBack"]),
                FlowStep(actionId: "excel.close", parameters: ["ExcelInstance": "%XL2%", "BeforeClosing": "Do not save document"]),

                // Compression round-trip
                FlowStep(actionId: "compression.zip", parameters: ["ArchivePath": zipPath, "SourcePaths": xmlPath]),
                FlowStep(actionId: "compression.unzip", parameters: ["ArchivePath": zipPath, "DestinationFolder": unzipDir]),

                // Shell & JavaScript scripting
                FlowStep(actionId: "scripting.javascript", parameters: ["Runtime": "JavaScriptCore", "Script": "6 * 7"], outputVariables: ["Output": "JSOut"]),
                FlowStep(actionId: "scripting.shell", parameters: ["Shell": "/bin/zsh", "Script": "echo ok_shell"], outputVariables: ["StandardOutput": "ShellOut"]),

                FlowStep(actionId: "variables.set", parameters: ["Value": "%ReadBack[0]['Name']%:%ReadBack[1]['Score']%"], outputVariables: ["Variable": "ExcelCheck"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Plain", direction: .output),
            FlowVariableDeclaration(name: "ShaHex", direction: .output),
            FlowVariableDeclaration(name: "XmlVal", direction: .output),
            FlowVariableDeclaration(name: "ExcelCheck", direction: .output),
            FlowVariableDeclaration(name: "JSOut", direction: .output),
            FlowVariableDeclaration(name: "ShellOut", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Plain"] == "TopSecret42")
        #expect(record.outputSnapshot["ShaHex"] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(record.outputSnapshot["XmlVal"] == "Gamma")
        #expect(record.outputSnapshot["ExcelCheck"] == "Ada:95")
        #expect(record.outputSnapshot["JSOut"] == "42")
        #expect(record.outputSnapshot["ShellOut"] == "ok_shell")
        #expect(FileManager.default.fileExists(atPath: (unzipDir as NSString).appendingPathComponent("data.xml")))
    }

    @Test func robinScriptRoundTrip() {
        let original = FlowDocument(name: "RobinTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "flow.comment", parameters: ["Text": "Demo"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "10"], outputVariables: ["Variable": "Limit"]),
                FlowStep(actionId: "loops.loop", parameters: ["StartIndex": "1", "EndIndex": "%Limit%", "Increment": "1"], outputVariables: ["LoopIndex": "Idx"]),
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%Idx%", "Operator": "Equal to (=)", "SecondOperand": "5"]),
                FlowStep(actionId: "loops.exit"),
                FlowStep(actionId: "conditionals.end"),
                FlowStep(actionId: "loops.end")
            ])
        ])
        let script = RobinScriptCodec.serialize(flow: original)
        let reparsed = RobinScriptCodec.parse(script)
        #expect(reparsed.count == 1)
        #expect(reparsed[0].steps.count == 7)
        #expect(reparsed[0].steps[1].actionId == "variables.set")
        #expect(reparsed[0].steps[2].actionId == "loops.loop")
        #expect(reparsed[0].steps[6].actionId == "loops.end")
    }

    @Test @MainActor func pdfKitAndVisionOCR() async throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("pad_ocr_pdf_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Render synthetic PNG containing crisp text for Vision OCR
        let imgURL = tmp.appendingPathComponent("sample.png")
        let size = NSSize(width: 480, height: 140)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 42),
            .foregroundColor: NSColor.black
        ]
        NSString(string: "INVOICE 2026").draw(at: NSPoint(x: 40, y: 45), withAttributes: attrs)
        img.unlockFocus()
        let tiff = img.tiffRepresentation!
        let png = NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
        try png.write(to: imgURL)

        // Create a 2-page PDF
        let pdfURL = tmp.appendingPathComponent("doc.pdf")
        let doc = PDFDocument()
        if let p1 = PDFPage(image: NSImage(data: png)!) { doc.insert(p1, at: 0) }
        if let p2 = PDFPage(image: NSImage(data: png)!) { doc.insert(p2, at: 1) }
        #expect(doc.write(to: pdfURL))

        let extractedPDFPath = tmp.appendingPathComponent("page1.pdf").path
        let flow = FlowDocument(name: "PDFAndOCRTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "pdf.page_count", parameters: ["FilePath": pdfURL.path], outputVariables: ["PageCount": "Count"]),
                FlowStep(actionId: "pdf.extract_pages", parameters: ["FilePath": pdfURL.path, "PageRange": "1", "DestinationPath": extractedPDFPath]),
                FlowStep(actionId: "ocr.extract_text", parameters: ["Source": "Image file on disk", "FilePath": imgURL.path, "RecognitionLevel": "Accurate"], outputVariables: ["OCRText": "OCR"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Count", direction: .output),
            FlowVariableDeclaration(name: "OCR", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Count"] == "2")
        #expect(FileManager.default.fileExists(atPath: extractedPDFPath))
        #expect((record.outputSnapshot["OCR"] ?? "").localizedCaseInsensitiveContains("INVOICE"))
    }

    @Test func mouseClickCoordinatesAndKeyMapping() {
        let clickDef = ActionCatalog.shared.action(id: "mouse.click")!
        let clickStep = clickDef.makeDefaultStep()
        #expect(clickStep.parameters["ClickLocation"] == "At specific coordinates (X, Y)")
        #expect(clickStep.parameters["X"] == "0")
        #expect(clickStep.parameters["Y"] == "0")
        #expect(clickDef.displaySentence(for: clickStep) == "Send Left click at (0, 0)")

        let dragDef = ActionCatalog.shared.action(id: "mouse.drag")!
        #expect(dragDef.parameters.contains { $0.key == "FromX" } && dragDef.parameters.contains { $0.key == "ToY" })

        let shortcutDef = ActionCatalog.shared.action(id: "keyboard.send_shortcut")!
        #expect(shortcutDef.parameters.first?.kind == .keyShortcut)

        #expect(InputSynthesisService.keyCode(forName: "Return") != nil)
        #expect(InputSynthesisService.keyCode(forName: "F5") != nil)
        #expect(InputSynthesisService.keyCode(forName: "Space") != nil)
        #expect(InputSynthesisService.keyCode(forName: "a") != nil)
    }

    @Test @MainActor func sqliteDatabaseAndCustomObjectProperty() async throws {
        let dbPath = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("macautomate_test_\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let flow = FlowDocument(name: "SQLTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "db.open_sqlite", parameters: ["DatabasePath": dbPath], outputVariables: ["SQLConnection": "DB"]),
                FlowStep(actionId: "db.execute_sql", parameters: ["SQLConnection": "%DB%", "SQLStatement": "CREATE TABLE tasks (id INTEGER PRIMARY KEY, title TEXT); INSERT INTO tasks (title) VALUES ('Build'), ('Verify');"]),
                FlowStep(actionId: "db.execute_sql", parameters: ["SQLConnection": "%DB%", "SQLStatement": "SELECT id, title FROM tasks ORDER BY id;"], outputVariables: ["QueryResult": "Rows"]),
                FlowStep(actionId: "db.close", parameters: ["SQLConnection": "%DB%"]),
                FlowStep(actionId: "variables.set_property", parameters: ["CustomObject": "%SummaryObj%", "PropertyName": "SecondTask", "Value": "%Rows[1]['title']%"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "%Rows.RowsCount%:%SummaryObj.SecondTask%"], outputVariables: ["Variable": "Result"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Result", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Result"] == "2:Verify")
    }

    @Test func robinMultiWordBlockRoundTrip() {
        let doc = FlowDocument(name: "BlockRoundTrip", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "flow.on_block_error", parameters: ["Name": "Guard", "Behavior": "Continue flow run"]),
                FlowStep(actionId: "conditionals.if_file_exists", parameters: ["Condition": "Exists", "FilePath": "/tmp/a.txt"]),
                FlowStep(actionId: "flow.wait", parameters: ["Duration": "1"]),
                FlowStep(actionId: "conditionals.end"),
                FlowStep(actionId: "flow.end_block_error")
            ])
        ])
        let script = RobinScriptCodec.serialize(flow: doc)
        let parsed = RobinScriptCodec.parse(script)
        let steps = parsed[0].steps
        #expect(steps.count == 5)
        #expect(steps[0].actionId == "flow.on_block_error")
        #expect(steps[1].actionId == "conditionals.if_file_exists")
        #expect(steps[3].actionId == "conditionals.end")
        #expect(steps[4].actionId == "flow.end_block_error")
    }

    @Test func inputSynthesisPlanHandlesModifiedStringsAndNewlines() {
        let cmdAbc = InputSynthesisService.buildKeyPlan(for: "{Command}abc")
        #expect(cmdAbc == [
            .key(CGKeyCode(kVK_ANSI_A), .maskCommand),
            .unicode(98),
            .unicode(99)
        ])

        let newlineTab = InputSynthesisService.buildKeyPlan(for: "a\nb\tc")
        #expect(newlineTab == [
            .unicode(97),
            .key(CGKeyCode(kVK_Return), []),
            .unicode(98),
            .key(CGKeyCode(kVK_Tab), []),
            .unicode(99)
        ])

        let cmdEnterSpace = InputSynthesisService.buildKeyPlan(for: "{Command}\n{Command} ")
        #expect(cmdEnterSpace == [
            .key(CGKeyCode(kVK_Return), .maskCommand),
            .key(CGKeyCode(kVK_Space), .maskCommand)
        ])
    }

    @Test @MainActor func loopExitAndNextUnwindInnerErrorAndSwitchScopes() async throws {
        // Outer On block error wraps a Loop; inside the loop, an inner Switch and inner On block error
        // are entered before Exit loop / Next loop. After Exit loop, a failing step must hit the OUTER
        // handler (not the unwound inner handler that runs InnerSubflow).
        let flow = FlowDocument(name: "LoopUnwindTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "variables.set", parameters: ["Value": "none"], outputVariables: ["Variable": "InnerHandled"]),
                FlowStep(actionId: "flow.on_block_error", parameters: ["Name": "OuterGuard", "Behavior": "Continue flow run", "RetryCount": "0", "RunSubflow": "OuterHandler"]),
                FlowStep(actionId: "loops.loop", parameters: ["StartIndex": "1", "EndIndex": "3", "Increment": "1"], outputVariables: ["LoopIndex": "Idx"]),
                FlowStep(actionId: "flow.on_block_error", parameters: ["Name": "InnerGuard", "Behavior": "Continue flow run", "RetryCount": "0", "RunSubflow": "InnerHandler"]),
                FlowStep(actionId: "conditionals.switch", parameters: ["ValueToCheck": "%Idx%"]),
                FlowStep(actionId: "conditionals.case", parameters: ["Operator": "Equal to (=)", "Value": "1"]),
                FlowStep(actionId: "loops.next"),
                FlowStep(actionId: "conditionals.case", parameters: ["Operator": "Equal to (=)", "Value": "2"]),
                FlowStep(actionId: "loops.exit"),
                FlowStep(actionId: "conditionals.end_switch"),
                FlowStep(actionId: "flow.end_block_error"),
                FlowStep(actionId: "loops.end"),
                // Deliberate failure outside the loop inside OuterGuard (nonexistent file raises error)
                FlowStep(actionId: "file.read_text", parameters: ["FilePath": "/nonexistent/macautomate_\(UUID().uuidString).txt"]),
                FlowStep(actionId: "flow.end_block_error")
            ]),
            Subflow(name: "InnerHandler", steps: [
                FlowStep(actionId: "variables.set", parameters: ["Value": "inner"], outputVariables: ["Variable": "InnerHandled"])
            ]),
            Subflow(name: "OuterHandler", steps: [
                FlowStep(actionId: "variables.set", parameters: ["Value": "outer"], outputVariables: ["Variable": "OuterHandled"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Idx", direction: .output),
            FlowVariableDeclaration(name: "InnerHandled", direction: .output),
            FlowVariableDeclaration(name: "OuterHandled", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Idx"] == "2")
        #expect(record.outputSnapshot["InnerHandled"] == "none")
        #expect(record.outputSnapshot["OuterHandled"] == "outer")
    }

    @Test @MainActor func flowStoreRenameAndCustomFormHeadless() async throws {
        let baseDir = FileManager.default.temporaryDirectory.appendingPathComponent("macautomate_store_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: baseDir) }

        let store = FlowStore(rootDirectory: baseDir)
        let f1 = store.createFlow(name: "Alpha")
        _ = store.createFlow(name: "Beta")
        store.renameFlow(id: f1.id, newName: "Beta")
        #expect(store.flow(id: f1.id)?.name == "Beta 2")
        store.renameFlow(id: f1.id, newName: "Gamma Report")
        #expect(store.flow(named: "Gamma Report")?.id == f1.id)

        let fieldsJSON = "[{\"key\":\"FullName\",\"label\":\"Name\",\"type\":\"text\",\"default\":\"Ada\"},{\"key\":\"Approved\",\"label\":\"Approved\",\"type\":\"checkbox\",\"default\":\"true\"}]"
        let flow = FlowDocument(name: "CustomFormTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "message.custom_form", parameters: [
                    "Title": "Intake",
                    "Message": "Fill details",
                    "FieldsJSON": fieldsJSON,
                    "SubmitLabel": "Confirm"
                ], outputVariables: ["CustomFormData": "FormData", "ButtonPressed": "Btn"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "%FormData.FullName%:%FormData.Approved%:%Btn%"], outputVariables: ["Variable": "Summary"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Summary", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Summary"] == "Ada:True:Confirm")

        let robin = RobinScriptCodec.serialize(flow: flow)
        let reparsed = RobinScriptCodec.parse(robin)
        #expect(reparsed.first?.steps.first?.actionId == "message.custom_form")
    }

    @Test func uiElementBackwardsCompatibilityTransferAndLaunchAgentPlist() throws {
        // Legacy PADUIElementRef JSON without new fallback fields
        let legacyJSON = """
        {
          "id": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
          "name": "Finder: Open",
          "appName": "Finder",
          "windowTitle": "Recents",
          "selector": [],
          "capturedAt": "2026-11-22T20:00:00Z"
        }
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let legacy = try dec.decode(PADUIElementRef.self, from: Data(legacyJSON.utf8))
        #expect(legacy.fallbackOCRText == nil)
        #expect(legacy.fallbackImageAssetId == nil)

        var upgraded = legacy
        let imgId = UUID()
        upgraded.fallbackOCRText = "Open"
        upgraded.fallbackImageAssetId = imgId
        upgraded.selector = [SelectorNode(role: "AXButton", attributes: [SelectorAttribute(name: "AXTitle", value: "Open")], ordinal: 2)]
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let roundTripped = try dec.decode(PADUIElementRef.self, from: enc.encode(upgraded))
        #expect(roundTripped.fallbackOCRText == "Open")
        #expect(roundTripped.fallbackImageAssetId == imgId)
        #expect(roundTripped.selector.first?.ordinal == 2)

        // Transfer & IMAP helpers
        let sftpURL = try TransferAndMailService.transferURL(protocolKind: "SFTP", host: "files.example.com", port: 2222, remotePath: "exports/out.csv")
        #expect(sftpURL.absoluteString == "sftp://files.example.com:2222/exports/out.csv")
        #expect(TransferAndMailService.parseIMAPSearchIds("* SEARCH 4 19 42\r\n") == ["4", "19", "42"])
        let parsedMsg = TransferAndMailService.parseRFC822Summary(
            id: "19",
            raw: "From: alerts@example.com\r\nSubject: Daily Digest\r\nDate: Sun, 22 Nov 2026 15:00:00 -0600\r\n\r\nBuild passed cleanly."
        )
        #expect(parsedMsg.from == "alerts@example.com")
        #expect(parsedMsg.subject == "Daily Digest")
        #expect(parsedMsg.preview == "Build passed cleanly.")

        // LaunchAgent plist schema
        let plistBytes = try LaunchAgentService.plistData(cliPath: "/Applications/MacAutomate.app/Contents/MacOS/macautomate-cli")
        let obj = try PropertyListSerialization.propertyList(from: plistBytes, format: nil) as? [String: Any]
        #expect(obj?["Label"] as? String == LaunchAgentService.label)
        #expect((obj?["ProgramArguments"] as? [String]) == ["/Applications/MacAutomate.app/Contents/MacOS/macautomate-cli", "trigger-daemon"])
        #expect(obj?["RunAtLoad"] as? Bool == true)
    }

    @Test func keychainVaultIsolatedRoundTrip() throws {
        let testService = "com.macautomate.vault.test.\(UUID().uuidString)"
        let credName = "TestSecret"
        defer { KeychainVaultService.delete(named: credName, service: testService) }

        try KeychainVaultService.save(VaultCredential(name: credName, username: "deploy", password: "s3cr3t-value", notes: "test"), service: testService)
        let loaded = KeychainVaultService.load(named: credName, service: testService)
        #expect(loaded?.username == "deploy")
        #expect(loaded?.password == "s3cr3t-value")
        let listed = KeychainVaultService.listCredentials(service: testService)
        #expect(listed.contains { $0.name == credName })
        let resolved = try KeychainVaultService.resolveSecret(explicitSecret: "vault:\(credName)", credentialName: "", service: testService)
        #expect(resolved.password == "s3cr3t-value")

        var missingThrew = false
        do {
            _ = try KeychainVaultService.resolveSecret(explicitSecret: "vault:DoesNotExist_\(UUID().uuidString)", credentialName: "", service: testService)
        } catch {
            missingThrew = true
        }
        #expect(missingThrew)

        KeychainVaultService.delete(named: credName, service: testService)
        #expect(KeychainVaultService.load(named: credName, service: testService) == nil)
    }

    @Test @MainActor func finderTagsLaunchctlAppsAndVisionBarcodeScan() async throws {
        // Generate QR code PNG via CoreImage
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("macautomate_mac_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let qrPath = tmpDir.appendingPathComponent("qr.png").path
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data("https://macautomate.local/verify".utf8), forKey: "inputMessage")
        let ciImage = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSBitmapImageRep(ciImage: ciImage)
        let pngData = rep.representation(using: .png, properties: [:])!
        try pngData.write(to: URL(fileURLWithPath: qrPath))

        let taggedFile = tmpDir.appendingPathComponent("tagged.txt").path
        try "hello".write(toFile: taggedFile, atomically: true, encoding: .utf8)

        let flow = FlowDocument(name: "MacOSOpsTest", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "macos.set_finder_tags", parameters: ["Path": taggedFile, "Mode": "Replace", "Tags": "Blue, Audit"]),
                FlowStep(actionId: "macos.set_finder_tags", parameters: ["Path": taggedFile, "Mode": "Add", "Tags": "Urgent"]),
                FlowStep(actionId: "macos.get_finder_tags", parameters: ["Path": taggedFile], outputVariables: ["Tags": "Tags"]),
                FlowStep(actionId: "macos.get_running_apps", parameters: ["IncludeBackground": "False"], outputVariables: ["FrontmostApp": "FrontApp"]),
                FlowStep(actionId: "macos.launchctl_list", parameters: ["Filter": "com.apple"], outputVariables: ["Labels": "LaunchLabels"]),
                FlowStep(actionId: "macos.wifi_info", outputVariables: ["WiFiInfo": "WiFi"]),
                FlowStep(actionId: "macos.focus_status", outputVariables: ["IsActive": "FocusOn"]),
                FlowStep(actionId: "ocr.scan_barcodes", parameters: ["Source": "Image file on disk", "FilePath": qrPath], outputVariables: ["FirstPayload": "QRPayload"]),
                FlowStep(actionId: "macos.trash_item", parameters: ["Path": taggedFile], outputVariables: ["TrashedFile": "Trashed"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "%Tags.Count%:%QRPayload%:%Trashed.Exists%"], outputVariables: ["Variable": "Out"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Out", direction: .output),
            FlowVariableDeclaration(name: "LaunchLabels", direction: .output),
            FlowVariableDeclaration(name: "FrontApp", direction: .output),
            FlowVariableDeclaration(name: "WiFi", direction: .output),
            FlowVariableDeclaration(name: "FocusOn", direction: .output),
            FlowVariableDeclaration(name: "Trashed", direction: .output)
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let record = await engine.runAndWait(flow: flow)
        if let trashedPath = record.outputSnapshot["Trashed"], !trashedPath.isEmpty {
            try? FileManager.default.removeItem(atPath: trashedPath)
        }
        #expect(record.status == .succeeded)
        #expect(record.outputSnapshot["Out"] == "3:https://macautomate.local/verify:True")
        #expect(!(record.outputSnapshot["LaunchLabels"] ?? "").isEmpty)
        #expect(ActionCatalog.shared.allActions.count >= 255)
    }

    @Test @MainActor func engineAutoUnregistersAndStopCancelsWaitAndSubprocess() async throws {
        // 1. 0-step flow auto-completes and unregisters from ActiveRunRegistry
        let emptyFlow = FlowDocument(name: "EmptyAutoStop", subflows: [Subflow(name: "Main", steps: [])], executionDelayMs: 0)
        var emptyCompletions: [FlowRunRecord] = []
        let emptyEngine = FlowExecutionEngine()
        emptyEngine.start(flow: emptyFlow, triggerSource: "Test") { rec in
            emptyCompletions.append(rec)
        }
        #expect(ActiveRunRegistry.shared.isRunning(flowId: emptyFlow.id))

        let deadline1 = Date().addingTimeInterval(2.0)
        while emptyCompletions.isEmpty && Date() < deadline1 {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(emptyCompletions.count == 1)
        #expect(emptyCompletions.first?.status == .succeeded)
        #expect(emptyEngine.status == .succeeded)
        #expect(!ActiveRunRegistry.shared.isRunning(flowId: emptyFlow.id))

        // 2. Stopping a long Wait flow unregisters immediately and fires onComplete once
        let waitFlow = FlowDocument(name: "LongWaitStop", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "flow.wait", parameters: ["Duration": "30"])
            ])
        ], executionDelayMs: 0)
        var waitCompletions: [FlowRunRecord] = []
        let waitEngine = FlowExecutionEngine()
        waitEngine.start(flow: waitFlow, triggerSource: "Test") { rec in
            waitCompletions.append(rec)
        }
        try await Task.sleep(nanoseconds: 60_000_000)
        #expect(ActiveRunRegistry.shared.isRunning(flowId: waitFlow.id))

        ActiveRunRegistry.shared.stop(flowId: waitFlow.id)
        #expect(!ActiveRunRegistry.shared.isRunning(flowId: waitFlow.id))
        #expect(waitEngine.status == .stopped)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(waitCompletions.count == 1)
        #expect(waitCompletions.first?.status == .stopped)

        // 3. Stopping a flow executing a blocking shell subprocess terminates the subprocess promptly
        let shellFlow = FlowDocument(name: "ShellStop", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "scripting.shell", parameters: ["Shell": "/bin/zsh", "Script": "sleep 30"])
            ])
        ], executionDelayMs: 0)
        var shellCompletions: [FlowRunRecord] = []
        let shellEngine = FlowExecutionEngine()
        let t0 = Date()
        shellEngine.start(flow: shellFlow, triggerSource: "Test") { rec in
            shellCompletions.append(rec)
        }
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(ActiveRunRegistry.shared.isRunning(flowId: shellFlow.id))

        ActiveRunRegistry.shared.stop(flowId: shellFlow.id)
        #expect(!ActiveRunRegistry.shared.isRunning(flowId: shellFlow.id))
        #expect(shellEngine.status == .stopped)
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(shellCompletions.count == 1)
        #expect(shellCompletions.first?.status == .stopped)
        #expect(Date().timeIntervalSince(t0) < 3.0)
    }

    @Test func multiProviderAIRoutingNormalizationAndSettingsMigration() throws {
        // Model normalization across providers
        #expect(AIProviderClient.normalizeModel("", for: .gemini) == "gemini-3.8-flash")
        #expect(AIProviderClient.normalizeModel("gemini-2.5-flash", for: .gemini) == "gemini-3.8-flash")
        #expect(AIProviderClient.normalizeModel("models/gemini-2.0-flash", for: .gemini) == "gemini-3.8-flash")
        #expect(AIProviderClient.normalizeModel("models/gemini-2.5-pro", for: .gemini) == "gemini-4-carbon")
        #expect(AIProviderClient.normalizeModel("gemini-4-hydrogen", for: .gemini) == "gemini-4-hydrogen")

        #expect(AIProviderClient.normalizeModel("gpt-4o", for: .openai) == "gpt-6.2-sol")
        #expect(AIProviderClient.normalizeModel("gpt-5-mini", for: .openai) == "gpt-6-luna")
        #expect(AIProviderClient.normalizeModel("gpt-6.1-terra", for: .openai) == "gpt-6.1-terra")

        #expect(AIProviderClient.normalizeModel("claude-3-5-sonnet-20241022", for: .anthropic) == "claude-sonnet-5-5")
        #expect(AIProviderClient.normalizeModel("claude-3-5-haiku-20241022", for: .anthropic) == "claude-haiku-5-5")
        #expect(AIProviderClient.normalizeModel("claude-opus-5-5", for: .anthropic) == "claude-opus-5-5")

        // Auto provider inference & resolution
        #expect(AIProviderClient.inferProvider(fromModel: "claude-sonnet-5-5") == .anthropic)
        #expect(AIProviderClient.inferProvider(fromModel: "gpt-6.1-terra") == .openai)
        #expect(AIProviderClient.inferProvider(fromModel: "grok-4.7") == .xai)
        #expect(AIProviderClient.inferProvider(fromModel: "openai/gpt-6.2-sol") == .openrouter)
        #expect(AIProviderClient.inferProvider(fromModel: "gemini-3.8-flash") == .gemini)

        let autoClaude = AIProviderClient.resolveTarget(explicitProvider: "auto", explicitModel: "claude-opus-5-5")
        #expect(autoClaude.provider == .anthropic)
        #expect(autoClaude.model == "claude-opus-5-5")

        let explicitOllama = AIProviderClient.resolveTarget(explicitProvider: "ollama", explicitModel: "")
        #expect(explicitOllama.provider == .ollama)
        #expect(!explicitOllama.model.isEmpty)

        // Code fence stripping
        #expect(AIProviderClient.stripCodeFences("```json\n{\"found\":true}\n```") == "{\"found\":true}")
        #expect(AIProviderClient.stripCodeFences("```robin\nWAIT 1\n```") == "WAIT 1")

        // Legacy settings migration
        let legacySettingsJSON = """
        {
          "defaultExecutionDelayMs": 150,
          "defaultGeminiModel": "gemini-2.5-flash",
          "appearanceMode": "Dark"
        }
        """
        let decoded = try JSONDecoder().decode(AppSettingsModel.self, from: Data(legacySettingsJSON.utf8))
        #expect(decoded.activeAIProvider == .gemini)
        #expect(decoded.defaultGeminiModel == "gemini-3.8-flash")
        #expect(decoded.model(for: .gemini) == "gemini-3.8-flash")
        #expect(decoded.themePreset == "Default")
        #expect(decoded.appearanceMode == "Dark")
        #expect(decoded.defaultExecutionDelayMs == 150)

        // Multi-provider settings round-trip
        var multi = AppSettingsModel()
        multi.activeAIProvider = .anthropic
        multi.setModel("gpt-6.1-terra", for: .openai)
        multi.setBaseURL("http://127.0.0.1:11434/v1", for: .ollama)
        let roundTripped = try JSONDecoder().decode(AppSettingsModel.self, from: JSONEncoder().encode(multi))
        #expect(roundTripped.activeAIProvider == .anthropic)
        #expect(roundTripped.model(for: .openai) == "gpt-6.1-terra")
        #expect(roundTripped.baseURL(for: .ollama) == "http://127.0.0.1:11434/v1")

        // Catalog multi-provider AI parameters
        let aiActions = ActionCatalog.shared.actions(for: .aiBuilder)
        #expect(aiActions.count == 5)
        for action in aiActions {
            let providerParam = action.parameters.first { $0.key == "Provider" }
            #expect(providerParam?.defaultValue == "auto")
            if case .dropdown(let opts)? = providerParam?.kind {
                let vals = Set(opts.map(\.value))
                #expect(vals.contains("auto"))
                #expect(vals.contains("gemini"))
                #expect(vals.contains("openai"))
                #expect(vals.contains("anthropic"))
                #expect(vals.contains("xai"))
                #expect(vals.contains("openrouter"))
                #expect(vals.contains("ollama"))
                #expect(vals.contains("lmstudio"))
                #expect(vals.contains("custom"))
            } else {
                Issue.record("Expected Provider dropdown on AI action \(action.id)")
            }
            let modelParam = action.parameters.first { $0.key == "Model" }
            #expect(modelParam?.kind == .aiModel)
        }
    }

    @Test func robinParserHandlesAIStyleSyntaxAndReportsDiagnostics() throws {
        let aiStyleScript = """
        LABEL Start
        MouseAndKeyboard.MoveMouseToImage(ImageId: \u{2018}Image_1\u{2019}, Tolerance: 20, SendClick: 'True') Out=> FoundX, FoundY
        MouseAndKeyboard.WaitForImage(ImageId: 'image2', Event: 'Appear', Tolerance: 85, TimeoutSeconds: 30) Out=> FoundX, FoundY
        IF (%FoundX% <> '') THEN
            WAIT(1.5)
        ENDIF
        GOTO Start
        """
        let res = RobinScriptCodec.parseWithDiagnostics(aiStyleScript)
        #expect(res.unrecognizedLines.isEmpty)
        let steps = res.subflows[0].steps
        #expect(steps.count == 7)
        #expect(steps[0].actionId == "flow.label")
        #expect(steps[1].actionId == "mouse.move_to_image")
        #expect(steps[1].parameters["ImageId"] == "Image_1")
        #expect(steps[1].parameters["Tolerance"] == "0.80")
        #expect(steps[1].parameters["SendClick"] == "Left click")
        #expect(steps[1].outputVariables["FoundX"] == "FoundX")
        #expect(steps[1].outputVariables["FoundY"] == "FoundY")

        #expect(steps[2].actionId == "mouse.wait_for_image")
        #expect(steps[2].parameters["Tolerance"] == "0.85")
        #expect(steps[3].actionId == "conditionals.if")
        #expect(steps[3].parameters["FirstOperand"] == "%FoundX%")
        #expect(steps[3].parameters["Operator"] == "Not equal to (<>)")
        #expect(steps[3].parameters["SecondOperand"] == "")
        #expect(steps[4].actionId == "flow.wait")
        #expect(steps[4].parameters["Duration"] == "1.5")
        #expect(steps[5].actionId == "conditionals.end")
        #expect(steps[6].actionId == "flow.goto")

        let badRes = RobinScriptCodec.parseWithDiagnostics("# Real comment\nNonExistent.Action Foo: 'bar'")
        #expect(badRes.unrecognizedLines.count == 1)
        #expect(badRes.unrecognizedLines.first?.lineNumber == 2)
    }

    @Test func colorTemplateMatcherDistinguishesColorsAndFuzzyResolvesImageAssets() throws {
        func makePNG(width: Int, height: Int, draw: (CGContext) -> Void) throws -> Data {
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )!
            NSGraphicsContext.saveGraphicsState()
            let gctx = NSGraphicsContext(bitmapImageRep: rep)!
            NSGraphicsContext.current = gctx
            draw(gctx.cgContext)
            NSGraphicsContext.restoreGraphicsState()
            return rep.representation(using: .png, properties: [:])!
        }

        // Screen with two equal-luminance colored boxes: crimson on top-left, bright green on bottom-right
        let screenPNG = try makePNG(width: 320, height: 240) { cg in
            cg.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.15, alpha: 1))
            cg.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            // Top-left in CG coordinates (y near top = 240 - 40 - 40 = 160)
            cg.setFillColor(CGColor(red: 0.85, green: 0.15, blue: 0.15, alpha: 1))
            cg.fill(CGRect(x: 30, y: 160, width: 40, height: 40))
            // Bottom-right in CG coordinates (x: 210..250, y: 40..80 -> top-left Y = 160..200, center (230, 180))
            cg.setFillColor(CGColor(red: 0.12, green: 0.82, blue: 0.28, alpha: 1))
            cg.fill(CGRect(x: 210, y: 40, width: 40, height: 40))
        }
        let templatePNG = try makePNG(width: 40, height: 40) { cg in
            cg.setFillColor(CGColor(red: 0.12, green: 0.82, blue: 0.28, alpha: 1))
            cg.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }

        #expect(abs(OCRAndVisionService.normalizeMatchThreshold(0.85) - 0.85) < 0.001)
        #expect(abs(OCRAndVisionService.normalizeMatchThreshold(85) - 0.85) < 0.001)
        #expect(abs(OCRAndVisionService.normalizeMatchThreshold(20) - 0.80) < 0.001)

        let match = try OCRAndVisionService.matchTemplate(
            inScreenPNG: screenPNG,
            templatePNG: templatePNG,
            tolerance: 0.90,
            logicalScreenSize: CGSize(width: 320, height: 240)
        )
        #expect(match.matched)
        #expect(match.bestScore >= 0.95)
        let pt = try #require(match.point)
        #expect(abs(pt.x - 230) <= 4)
        #expect(abs(pt.y - 180) <= 4)

        // Verify fuzzy image asset resolution ('image2' resolves 'Image_2')
        let flow = FlowDocument(
            name: "AssetMatch",
            images: [FlowImageAsset(name: "Image_2", pngData: templatePNG, width: 40, height: 40)]
        )
        let ctx = ExecutionContext(flow: flow)
        let step = FlowStep(actionId: "mouse.move_to_image", parameters: ["ImageId": "image2"])
        let resolved = try ctx.resolveImageAsset(step)
        #expect(resolved.name == "Image_2")
    }

    @Test @MainActor func phase1SecurityAndBaselineRegressionSuite() async throws {
        // 1. ProcessRunner: fast commands, trailing-only newline trim, EPIPE safety, AppleScript argv, JS escaping, path guard
        let fast = try await ProcessRunner.run(executable: "/bin/echo", arguments: ["hello"])
        #expect(fast.exitCode == 0)
        #expect(fast.stdout == "hello")

        let leadingNewline = try await ProcessRunner.run(executable: "/usr/bin/printf", arguments: ["\nkeep\n\n"])
        #expect(leadingNewline.stdout == "\nkeep")

        // Child exits immediately without reading stdin -> should not crash with SIGPIPE/EPIPE
        let earlyExit = try await ProcessRunner.run(
            executable: "/usr/bin/true",
            arguments: [],
            stdinData: Data(repeating: 0x41, count: 131_072)
        )
        #expect(earlyExit.exitCode == 0)

        let applePayload = "quote \" backslash \\ line1\nline2"
        let asRes = try await ProcessRunner.runAppleScript(
            "on run argv\nreturn item 1 of argv\nend run",
            arguments: [applePayload]
        )
        #expect(asRes.exitCode == 0)
        #expect(asRes.stdout == applePayload)

        let jsLit = ProcessRunner.jsStringLiteral("a\"b\nc\r\u{2028}d")
        #expect(jsLit.contains("\\\""))
        #expect(jsLit.contains("\\n"))
        #expect(jsLit.contains("\\r"))
        #expect(jsLit.contains("\\u2028"))

        #expect(throws: Error.self) {
            _ = try ProcessRunner.validateSinglePathComponent("../escape", field: "name")
        }
        #expect(throws: Error.self) {
            _ = try TransferAndMailService.escapeCurlConfig("user\noutput = /tmp/pwn", field: "credentials")
        }

        // 2. IMAP unfolded headers + RFC 2047 UTF-8 Base64 decoding
        let foldedMsg = TransferAndMailService.parseRFC822Summary(
            id: "42",
            raw: "From: bot@example.com\r\nSubject: =?UTF-8?B?SGVsbG8=?=\r\n World\r\nDate: Mon, 23 Nov 2026 10:00:00 +0000\r\n\r\nBody text"
        )
        #expect(foldedMsg.subject == "Hello World")

        // 3. PermissionsService.snapshot() must not crash in unbundled test processes
        let permSnap = await PermissionsService.snapshot()
        #expect(permSnap.notificationsAuthorized == false)

        // 4. InputSynthesisService: preserves JSON braces case, single Return for CRLF, surrogate pair for non-BMP
        let jsonPlan = InputSynthesisService.buildKeyPlan(for: "{\"Name\": \"Alice\"}")
        let reconstructed = String(jsonPlan.compactMap { act -> Character? in
            if case .unicode(let u) = act, let s = UnicodeScalar(u) { return Character(s) }
            return nil
        })
        #expect(reconstructed == "{\"Name\": \"Alice\"}")

        let crlfPlan = InputSynthesisService.buildKeyPlan(for: "a\r\nb")
        #expect(crlfPlan == [.unicode(97), .key(CGKeyCode(kVK_Return), []), .unicode(98)])

        let emojiPlan = InputSynthesisService.buildKeyPlan(for: "😀")
        #expect(emojiPlan.count == 1)
        if case .unicodePair(let hi, let lo) = emojiPlan[0] {
            #expect(hi == 0xD83D && lo == 0xDE00)
        } else {
            Issue.record("Expected surrogate pair for non-BMP scalar")
        }

        // 5. Variables increase/decrease with %Counter%, Descending sort with duplicates, Python default, UTC DateTime, PBKDF2 AES, empty CSV, sensitive masking
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("macautomate_p1_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let emptyCSV = tmpDir.appendingPathComponent("empty.csv").path
        try "".write(toFile: emptyCSV, atomically: true, encoding: .utf8)

        let flow = FlowDocument(
            name: "Phase1Fixes",
            subflows: [
                Subflow(name: "Main", steps: [
                    FlowStep(actionId: "variables.set", parameters: ["Value": "5"], outputVariables: ["Variable": "Counter"]),
                    FlowStep(actionId: "variables.increase", parameters: ["VariableName": "%Counter%", "Value": "3"]),
                    FlowStep(actionId: "variables.decrease", parameters: ["VariableName": "Counter", "Value": "2"]),
                    FlowStep(actionId: "variables.create_list", parameters: ["InitialItems": "2, 1, 2, 3, 1"], outputVariables: ["List": "Nums"]),
                    FlowStep(actionId: "variables.sort_list", parameters: ["List": "%Nums%", "SortOrder": "Descending"]),
                    FlowStep(actionId: "scripting.python", parameters: ["PythonPath": "/usr/bin/env python3", "Script": "print(6 * 7)"], outputVariables: ["Output": "PyOut"]),
                    FlowStep(actionId: "datetime.current", parameters: ["TimeZone": "UTC date and time"], outputVariables: ["CurrentDateTime": "UtcNow"]),
                    FlowStep(actionId: "file.read_csv", parameters: ["FilePath": emptyCSV, "FirstLineContainsColumnNames": "False"], outputVariables: ["CSVTable": "EmptyTbl"]),
                    FlowStep(actionId: "crypto.encrypt_text", parameters: ["Text": "hello", "Key": "pw"], outputVariables: ["EncryptedText": "Enc1"]),
                    FlowStep(actionId: "crypto.encrypt_text", parameters: ["Text": "hello", "Key": "pw"], outputVariables: ["EncryptedText": "Enc2"]),
                    FlowStep(actionId: "crypto.decrypt_text", parameters: ["EncryptedText": "%Enc1%", "Key": "pw"], outputVariables: ["DecryptedText": "Dec1"]),
                    FlowStep(actionId: "variables.set", parameters: ["Value": "top-secret-token"], outputVariables: ["Variable": "SecretOut"]),
                    FlowStep(actionId: "variables.set", parameters: ["Value": "%Counter%|%Nums[0]%|%Nums[4]%|%PyOut%|%EmptyTbl.RowsCount%|%Dec1%"], outputVariables: ["Variable": "Summary"])
                ])
            ],
            outputVariables: [
                FlowVariableDeclaration(name: "Summary", direction: .output),
                FlowVariableDeclaration(name: "UtcNow", direction: .output),
                FlowVariableDeclaration(name: "Enc1", direction: .output),
                FlowVariableDeclaration(name: "Enc2", direction: .output),
                FlowVariableDeclaration(name: "SecretOut", direction: .output, isSensitive: true)
            ],
            executionDelayMs: 0
        )

        let before = Date()
        let engine = FlowExecutionEngine()
        let rec = await engine.runAndWait(flow: flow)
        let after = Date()
        #expect(rec.status == .succeeded)
        #expect(rec.outputSnapshot["Summary"] == "6|3|1|42|0|hello")
        #expect(rec.outputSnapshot["SecretOut"] == "••••••••")
        // Salted PBKDF2 must produce distinct ciphertexts for identical plaintexts
        #expect(rec.outputSnapshot["Enc1"] != rec.outputSnapshot["Enc2"])
        if let utcStr = rec.outputSnapshot["UtcNow"], let parsedUTC = PADValue.parseDate(utcStr) {
            #expect(parsedUTC.timeIntervalSince1970 >= before.timeIntervalSince1970 - 5)
            #expect(parsedUTC.timeIntervalSince1970 <= after.timeIntervalSince1970 + 5)
        } else {
            Issue.record("UtcNow output missing or unparseable")
        }

        // 6. XLSXArchive handles absolute /xl/worksheets/sheet1.xml targets and non-finite numeric strings cleanly
        let xlsxPath = tmpDir.appendingPathComponent("special.xlsx").path
        let wb = ExcelWorkbookSession(id: "wb1", filePath: xlsxPath, sheets: [
            ExcelSheetModel(name: "Data", cells: [["NaN", "Infinity", "0x10", "007", "42.5"]])
        ])
        try wb.save(to: xlsxPath)
        let reopened = try ExcelWorkbookSession.open(path: xlsxPath, id: "wb2")
        #expect(reopened.activeSheet.getCell(row1Based: 1, col1Based: 1) == "NaN")
        #expect(reopened.activeSheet.getCell(row1Based: 1, col1Based: 2) == "Infinity")
        #expect(reopened.activeSheet.getCell(row1Based: 1, col1Based: 3) == "0x10")
        #expect(reopened.activeSheet.getCell(row1Based: 1, col1Based: 4) == "007")
        #expect(reopened.activeSheet.getCell(row1Based: 1, col1Based: 5) == "42.5")
    }

    @Test @MainActor func phase2EngineRobinValidatorPersistenceSuite() async throws {
        // 1. PAD expressions: literals, slicing, list concat, modulo, literal %, short-circuit, DataRow dual indexing
        let scope = VariableScope(initial: [
            "L1": .list([.number(1), .number(2)]),
            "L2": .list([.number(3), .number(4)]),
            "Obj": .object(["empty": .text("ok"), "not": .number(9)]),
            "Table": .dataTable(PADDataTable(
                columns: ["Name", "Score"],
                rows: [[.text("Ada"), .number(98)], [.text("Linus"), .number(95)]]
            ))
        ])

        #expect(try ExpressionEvaluator.evaluateParameter("%[]%", scope: scope) == .list([]))
        #expect(try ExpressionEvaluator.evaluateParameter("%[10, 20, 30]%", scope: scope).asList.count == 3)
        let dictLit = try ExpressionEvaluator.evaluateParameter("%{'a': 1, 'b': 'it''s'}%", scope: scope)
        #expect(dictLit.property(named: "b") == .text("it's"))
        let tblLit = try ExpressionEvaluator.evaluateParameter("%{ ^['Col1', 'Col2'], ['x', 1], ['y', 2] }%", scope: scope)
        #expect(tblLit.property(named: "RowsCount") == .number(2))
        #expect(try ExpressionEvaluator.evaluateParameter("%Table[0][0]%", scope: scope) == .text("Ada"))
        #expect(try ExpressionEvaluator.evaluateParameter("%Table[0]['Score']%", scope: scope) == .number(98))
        #expect(try ExpressionEvaluator.evaluateParameter("%Table[1].Name%", scope: scope) == .text("Linus"))
        #expect(try ExpressionEvaluator.evaluateParameter("%L1 + L2%", scope: scope).asList.count == 4)
        #expect(try ExpressionEvaluator.evaluateParameter("%(L1 + L2)[1:3]%", scope: scope) == .list([.number(2), .number(3)]))
        #expect(try ExpressionEvaluator.evaluateParameter("%'Hello World'[0:5]%", scope: scope) == .text("Hello"))
        #expect(try ExpressionEvaluator.evaluateParameter("%10 % 3%", scope: scope) == .number(1))
        #expect(try ExpressionEvaluator.evaluateParameter("%10 mod 4%", scope: scope) == .number(2))
        #expect(try ExpressionEvaluator.evaluateString("Rate: 50%, 60%", scope: scope) == "Rate: 50%, 60%")
        #expect(try ExpressionEvaluator.evaluateParameter("%Obj.empty%", scope: scope) == .text("ok"))
        #expect(try ExpressionEvaluator.evaluateParameter("%Obj.not%", scope: scope) == .number(9))
        // Short-circuit prevents division by zero on RHS
        #expect(try ExpressionEvaluator.evaluateParameter("%false AND (1 / 0 = 0)%", scope: scope) == .boolean(false))
        #expect(try ExpressionEvaluator.evaluateParameter("%true OR (1 / 0 = 0)%", scope: scope) == .boolean(true))
        // Unknown condition operator throws instead of defaulting to equality
        var threwUnknownOp = false
        do {
            _ = try ExpressionEvaluator.evaluateConditionValues(lhs: .number(1), op: "BogusOp", rhs: .number(1))
        } catch {
            threwUnknownOp = true
        }
        #expect(threwUnknownOp)
        // NaN comparisons do not claim equality
        #expect(try !ExpressionEvaluator.evaluateConditionValues(lhs: .number(.nan), op: "Equal to (=)", rhs: .number(.nan)))
        #expect(try ExpressionEvaluator.evaluateConditionValues(lhs: .number(.nan), op: "Not equal to (<>)", rhs: .number(.nan)))
        // Safe JSON on NaN does not trap
        #expect(PADValue.number(.nan).toJSONString() == "null")

        // 2. Typed FlowValidator catches structural mismatches, orphans, missing refs, and required params
        let invalidFlow = FlowDocument(name: "Broken", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "1", "Operator": "Equal to (=)", "SecondOperand": "1"]),
                FlowStep(actionId: "conditionals.end_switch"),
                FlowStep(actionId: "loops.next"),
                FlowStep(actionId: "flow.goto", parameters: ["LabelName": "MissingLbl"]),
                FlowStep(actionId: "flow.run_subflow", parameters: ["SubflowName": "NoSuchSub"]),
                FlowStep(actionId: "file.read_text", parameters: ["FilePath": ""])
            ])
        ])
        let issues = FlowValidator.validate(flow: invalidFlow)
        #expect(issues.contains { $0.message.contains("End switch") })
        #expect(issues.contains { $0.message.contains("Unclosed 'If'") })
        #expect(issues.contains { $0.message.contains("inside a Loop") })
        #expect(issues.contains { $0.message.contains("MissingLbl") })
        #expect(issues.contains { $0.message.contains("NoSuchSub") })
        #expect(issues.contains { $0.message.contains("missing required parameter") })

        // 3. Disabled Else branch does not execute; nested On block error rethrow bubbles; exhausted Retry block rethrows;
        //    step-level OnErrorConfig executes setVariable even on throwError; Switch/Case does not double-evaluate
        let controlFlow = FlowDocument(name: "ControlFlowParity", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "variables.set", parameters: ["Value": "init"], outputVariables: ["Variable": "BranchRes"]),
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "1", "Operator": "Equal to (=)", "SecondOperand": "2"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "if"], outputVariables: ["Variable": "BranchRes"]),
                FlowStep(actionId: "conditionals.else", isEnabled: false),
                FlowStep(actionId: "variables.set", parameters: ["Value": "disabled_else"], outputVariables: ["Variable": "BranchRes"]),
                FlowStep(actionId: "conditionals.end"),

                // Switch/Case with literal '%Secret%' string must NOT evaluate %Secret% a second time
                FlowStep(actionId: "variables.set", parameters: ["Value": "EXPANDED"], outputVariables: ["Variable": "Secret"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "%%Secret%%"], outputVariables: ["Variable": "RawToken"]),
                FlowStep(actionId: "conditionals.switch", parameters: ["ValueToCheck": "%RawToken%"]),
                FlowStep(actionId: "conditionals.case", parameters: ["Operator": "Equal to (=)", "Value": "%%Secret%%"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "literal_match"], outputVariables: ["Variable": "SwitchRes"]),
                FlowStep(actionId: "conditionals.end_switch"),

                // Nested On block error: inner Retry block exhausts retries -> bubbles to outer Continue flow run;
                // failing step has throwError + setVariableName which MUST still execute before throwing
                FlowStep(actionId: "flow.on_block_error", parameters: ["Name": "OuterCatch", "Behavior": "Continue flow run"]),
                FlowStep(actionId: "flow.on_block_error", parameters: ["Name": "InnerRetry", "Behavior": "Retry block", "RetryCount": "1", "RetryIntervalSec": "0.01"]),
                FlowStep(
                    actionId: "text.to_number",
                    parameters: ["Text": "bad"],
                    outputVariables: ["Number": "N"],
                    onError: OnErrorConfig(
                        policy: .throwError,
                        setVariableName: "StepErrFlag",
                        setVariableValue: "set_before_throw",
                        additionalVariableRules: [OnErrorVariableRule(variableName: "ExtraFlag", valueExpression: "extra_ok")]
                    )
                ),
                FlowStep(actionId: "flow.end_block_error"),
                FlowStep(actionId: "variables.set", parameters: ["Value": "should_not_run"], outputVariables: ["Variable": "AfterInner"]),
                FlowStep(actionId: "flow.end_block_error"),

                // Goto unwinds loop stack cleanly
                FlowStep(actionId: "loops.loop", parameters: ["StartIndex": "1", "EndIndex": "5", "Increment": "1"], outputVariables: ["LoopIndex": "GIdx"]),
                FlowStep(actionId: "flow.goto", parameters: ["LabelName": "AfterLoop"]),
                FlowStep(actionId: "loops.end"),
                FlowStep(actionId: "flow.label", parameters: ["Name": "AfterLoop"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": "%BranchRes%|%SwitchRes%|%StepErrFlag%|%ExtraFlag%|%AfterInner%|%GIdx%"], outputVariables: ["Variable": "Final"])
            ])
        ], outputVariables: [
            FlowVariableDeclaration(name: "Final", direction: .output),
            FlowVariableDeclaration(name: "AfterInner", direction: .output, defaultValue: "bubbled")
        ], executionDelayMs: 0)

        let engine = FlowExecutionEngine()
        let controlRec = await engine.runAndWait(flow: controlFlow)
        #expect(controlRec.status == .succeeded)
        #expect(controlRec.outputSnapshot["Final"] == "init|literal_match|set_before_throw|extra_ok|bubbled|1")

        // 4. Lossless Robin round-trip: DISABLE, breakpoint, note, disabledOutputs, ON ERROR, multiline, EXIT DESCRIPTION, Is empty, spaced LOOP
        let richStep = FlowStep(
            actionId: "file.read_text",
            parameters: ["FilePath": "/tmp/a\nb.txt", "StoreContentAs": "Single text value"],
            outputVariables: ["FileContents": "Doc"],
            disabledOutputs: ["FileContents"],
            isEnabled: false,
            hasBreakpoint: true,
            comment: "Read config\nline 2",
            onError: OnErrorConfig(
                policy: .continueFlow,
                retryEnabled: true,
                retryCount: 2,
                retryIntervalSec: 0.5,
                continueMode: .goToLabel,
                goToLabelName: "Recover",
                runSubflowName: "Cleanup",
                setVariableName: "ErrVar",
                setVariableValue: "fallback",
                additionalVariableRules: [OnErrorVariableRule(variableName: "Code", valueExpression: "404")]
            )
        )
        let richFlow = FlowDocument(name: "RobinLossless", subflows: [
            Subflow(name: "Main", steps: [
                richStep,
                FlowStep(actionId: "conditionals.if", parameters: ["FirstOperand": "%Doc%", "Operator": "Is empty", "SecondOperand": ""]),
                FlowStep(actionId: "flow.stop", parameters: ["Result": "With error message", "ErrorMessage": "Missing doc"]),
                FlowStep(actionId: "conditionals.end"),
                FlowStep(actionId: "loops.loop", parameters: ["StartIndex": "%Start + 1%", "EndIndex": "%End%", "Increment": "1"], outputVariables: ["LoopIndex": "K"]),
                FlowStep(actionId: "loops.end"),
                FlowStep(actionId: "flow.label", parameters: ["Name": "Recover"])
            ]),
            Subflow(name: "Cleanup", steps: [
                FlowStep(actionId: "flow.comment", parameters: ["Text": "cleanup"])
            ])
        ])
        let robinText = RobinScriptCodec.serialize(flow: richFlow)
        let parsedRes = RobinScriptCodec.parseWithDiagnostics(robinText)
        #expect(parsedRes.unrecognizedLines.isEmpty)
        #expect(parsedRes.subflows.count == 2)
        let p0 = parsedRes.subflows[0].steps[0]
        #expect(!p0.isEnabled)
        #expect(p0.hasBreakpoint)
        #expect(p0.comment == "Read config\nline 2")
        #expect(p0.disabledOutputs == ["FileContents"])
        #expect(p0.parameters["FilePath"] == "/tmp/a\nb.txt")
        #expect(p0.onError.retryEnabled && p0.onError.retryCount == 2)
        #expect(p0.onError.policy == .continueFlow && p0.onError.continueMode == .goToLabel)
        #expect(p0.onError.goToLabelName == "Recover")
        #expect(p0.onError.setVariableName == "ErrVar" && p0.onError.setVariableValue == "fallback")
        #expect(p0.onError.additionalVariableRules.count == 1 && p0.onError.additionalVariableRules[0].variableName == "Code")
        #expect(p0.onError.runSubflowName == "Cleanup")
        #expect(parsedRes.subflows[0].steps[1].parameters["Operator"] == "Is empty")
        #expect(parsedRes.subflows[0].steps[2].parameters["Result"] == "With error message")
        #expect(parsedRes.subflows[0].steps[2].parameters["ErrorMessage"] == "Missing doc")
        #expect(parsedRes.subflows[0].steps[4].parameters["StartIndex"] == "%Start + 1%")

        // 5. FlowStore recordRun preserves .padflow modifiedAt and does not clobber disk; duplicateFlow makes unique names
        let storeDir = FileManager.default.temporaryDirectory.appendingPathComponent("macautomate_p2_store_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: storeDir) }
        let store = FlowStore(rootDirectory: storeDir)
        let created = store.createFlow(name: "Report")
        let origMod = created.modifiedAt
        let dup1 = store.duplicateFlow(created)
        let dup2 = store.duplicateFlow(created)
        #expect(dup1.name != dup2.name)
        store.recordRun(FlowRunRecord(flowId: created.id, flowName: created.name, status: .succeeded, durationMs: 12, stepsExecuted: 3))
        #expect(store.flow(id: created.id)?.modifiedAt == origMod)
        #expect(store.flow(id: created.id)?.lastRunStatus == .succeeded)
    }

    @Test @MainActor func phase4AutomationAndNewActionsSuite() async throws {
        let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("macautomate_p4_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        // 1. Persistent TerminalSessionState preserves working directory and env across commands
        let termDir = tmpRoot.appendingPathComponent("term_work")
        try FileManager.default.createDirectory(at: termDir, withIntermediateDirectories: true)
        let termFlow = FlowDocument(name: "TermPersist", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "terminal.open", parameters: ["Mode": "Local Shell (/bin/zsh)", "WorkingDirectory": tmpRoot.path], outputVariables: ["TerminalSession": "T"]),
                FlowStep(actionId: "terminal.run_command", parameters: ["TerminalSession": "%T%", "Command": "cd term_work && export MA_P4_FLAG=persistent_ok"], outputVariables: ["Output": "Out1", "ExitCode": "Code1"]),
                FlowStep(actionId: "terminal.run_command", parameters: ["TerminalSession": "%T%", "Command": "basename \"$(pwd)\" && printf '%s' \"$MA_P4_FLAG\""], outputVariables: ["Output": "Out2", "ExitCode": "Code2"]),
                FlowStep(actionId: "terminal.close", parameters: ["TerminalSession": "%T%"])
            ])
        ])
        let termEngine = FlowExecutionEngine()
        let termRec = await termEngine.runAndWait(flow: termFlow)
        #expect(termRec.status == .succeeded)
        let termVars = Dictionary(uniqueKeysWithValues: termEngine.liveVariables)
        #expect(termVars["Code1"] == .number(0))
        #expect(termVars["Code2"] == .number(0))
        let out2 = termVars["Out2"]?.asString ?? ""
        #expect(out2.contains("term_work") && out2.contains("persistent_ok"))

        // 2. Non-destructive XLSX save preserves styles.xml, cols, mergeCells, and per-cell s="..."
        let styledStage = tmpRoot.appendingPathComponent("styled_xlsx_src")
        try FileManager.default.createDirectory(at: styledStage.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: styledStage.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: styledStage.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)

        let customStyles = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="1"><font><b/><sz val="14"/></font></fonts><cellXfs count="2"><xf/><xf fontId="0"/></cellXfs></styleSheet>
        """
        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>
        """.write(to: styledStage.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """.write(to: styledStage.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """.write(to: styledStage.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        </Relationships>
        """.write(to: styledStage.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        try customStyles.write(to: styledStage.appendingPathComponent("xl/styles.xml"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <cols><col min="1" max="1" width="24" customWidth="1"/></cols>
          <sheetData>
            <row r="1" ht="22"><c r="A1" s="1" t="inlineStr"><is><t>Header</t></is></c></row>
          </sheetData>
          <mergeCells count="1"><mergeCell ref="A1:A2"/></mergeCells>
        </worksheet>
        """.write(to: styledStage.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)

        let styledXlsx = tmpRoot.appendingPathComponent("styled.xlsx")
        let zipRes = try await ProcessRunner.run(executable: "/usr/bin/zip", arguments: ["-qr", styledXlsx.path, "."], workingDirectory: styledStage.path)
        #expect(zipRes.exitCode == 0)

        let wb = try ExcelWorkbookSession.open(path: styledXlsx.path, id: "wb1")
        wb.activeSheet.setCell(row1Based: 1, col1Based: 2, value: "42")
        wb.sheets.append(ExcelSheetModel(name: "Summary", cells: [["Total"]]))
        try wb.save(to: styledXlsx.path)

        let verifyStage = tmpRoot.appendingPathComponent("styled_xlsx_out")
        try FileManager.default.createDirectory(at: verifyStage, withIntermediateDirectories: true)
        let unzipRes = try await ProcessRunner.run(executable: "/usr/bin/unzip", arguments: ["-q", styledXlsx.path, "-d", verifyStage.path])
        #expect(unzipRes.exitCode == 0)
        let savedStyles = try String(contentsOf: verifyStage.appendingPathComponent("xl/styles.xml"), encoding: .utf8)
        let savedSheet1 = try String(contentsOf: verifyStage.appendingPathComponent("xl/worksheets/sheet1.xml"), encoding: .utf8)
        #expect(savedStyles == customStyles)
        #expect(savedSheet1.contains("customWidth=\"1\""))
        #expect(savedSheet1.contains("<mergeCell ref=\"A1:A2\"/>"))
        #expect(savedSheet1.contains("r=\"A1\" s=\"1\""))

        let reopened = try ExcelWorkbookSession.open(path: styledXlsx.path, id: "wb2")
        #expect(reopened.sheets.map(\.name) == ["Sheet1", "Summary"])
        #expect(reopened.sheets[0].getCell(row1Based: 1, col1Based: 1) == "Header")
        #expect(reopened.sheets[0].getCell(row1Based: 1, col1Based: 2) == "42")
        #expect(reopened.sheets[1].getCell(row1Based: 1, col1Based: 1) == "Total")

        // 3. Parameterized SQLite & transactions (Begin / Rollback / Commit)
        let dbPath = tmpRoot.appendingPathComponent("phase4.sqlite").path
        let injectionText = "O'Reilly'; DROP TABLE notes; --"
        let sqlFlow = FlowDocument(name: "SQLParamTx", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "db.open_sqlite", parameters: ["DatabasePath": dbPath], outputVariables: ["SQLConnection": "DB"]),
                FlowStep(actionId: "db.execute_sql", parameters: ["SQLConnection": "%DB%", "SQLStatement": "CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT);"]),
                FlowStep(actionId: "db.transaction", parameters: ["SQLConnection": "%DB%", "Operation": "Begin"]),
                FlowStep(actionId: "db.execute_sql", parameters: ["SQLConnection": "%DB%", "SQLStatement": "INSERT INTO notes (body) VALUES (?);", "ParametersJSON": "[\"rolled_back\"]"]),
                FlowStep(actionId: "db.transaction", parameters: ["SQLConnection": "%DB%", "Operation": "Rollback"]),
                FlowStep(actionId: "db.transaction", parameters: ["SQLConnection": "%DB%", "Operation": "Begin"]),
                FlowStep(actionId: "variables.set", parameters: ["Value": injectionText], outputVariables: ["Variable": "Evil"]),
                FlowStep(actionId: "variables.create_list", parameters: ["InitialItems": ""], outputVariables: ["List": "Params"]),
                FlowStep(actionId: "variables.add_to_list", parameters: ["Item": "%Evil%", "List": "%Params%"]),
                FlowStep(actionId: "db.execute_sql", parameters: ["SQLConnection": "%DB%", "SQLStatement": "INSERT INTO notes (body) VALUES (?);", "ParametersJSON": "%Params%"]),
                FlowStep(actionId: "db.transaction", parameters: ["SQLConnection": "%DB%", "Operation": "Commit"]),
                FlowStep(actionId: "db.execute_sql", parameters: ["SQLConnection": "%DB%", "SQLStatement": "SELECT body FROM notes;"], outputVariables: ["QueryResult": "Rows"]),
                FlowStep(actionId: "db.close", parameters: ["SQLConnection": "%DB%"])
            ])
        ])
        let sqlEngine = FlowExecutionEngine()
        let sqlRec = await sqlEngine.runAndWait(flow: sqlFlow)
        #expect(sqlRec.status == .succeeded)
        let sqlVars = Dictionary(uniqueKeysWithValues: sqlEngine.liveVariables)
        if case .dataTable(let dt) = sqlVars["Rows"] {
            #expect(dt.rows.count == 1)
            #expect(dt.rows[0][0] == .text(injectionText))
        } else {
            Issue.record("Expected DataTable QueryResult")
        }

        // 4. Dynamic %Var% UI selector evaluation
        let dynScope = VariableScope(initial: ["BtnLabel": .text("Save Draft"), "App": .text("Notes")])
        let dynRef = PADUIElementRef(
            name: "DynamicBtn",
            appName: "%App%",
            selector: [
                SelectorNode(role: "AXButton", attributes: [
                    SelectorAttribute(name: "AXTitle", op: .equals, value: "%BtnLabel%", isEnabled: true)
                ])
            ]
        )
        let resolvedNodes = AccessibilityService.evaluateSelectorVariables(dynRef.selector, scope: dynScope)
        #expect(resolvedNodes[0].attributes[0].value == "Save Draft")

        // 5. All new PAD actions: log_message, text.crop, List/DataTable/Object actions + Robin round-trip
        let actionsFlow = FlowDocument(name: "Phase4Actions", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "flow.log_message", parameters: ["Message": "Phase 4 marker", "Severity": "Warning"]),
                FlowStep(actionId: "text.crop", parameters: ["Text": "ID=[A-99] END", "Mode": "Get text between two flags", "StartFlag": "[", "EndFlag": "]", "IgnoreCase": "False"], outputVariables: ["CroppedText": "CropMid", "IsFlagFound": "CropMidFound"]),
                FlowStep(actionId: "text.crop", parameters: ["Text": "hello:world", "Mode": "Get text before flag", "EndFlag": ":", "IgnoreCase": "False"], outputVariables: ["CroppedText": "CropBefore"]),
                FlowStep(actionId: "text.crop", parameters: ["Text": "hello:world", "Mode": "Get text after flag", "StartFlag": ":", "IgnoreCase": "False"], outputVariables: ["CroppedText": "CropAfter"]),
                FlowStep(actionId: "text.crop", parameters: ["Text": "abc", "Mode": "Get text after flag", "StartFlag": "zzz", "IgnoreCase": "False"], outputVariables: ["CroppedText": "CropMiss", "IsFlagFound": "CropMissFound"]),

                // List actions
                FlowStep(actionId: "variables.create_list", parameters: ["InitialItems": "Apple,Banana,Cherry"], outputVariables: ["List": "L1"]),
                FlowStep(actionId: "variables.create_list", parameters: ["InitialItems": "banana,Date"], outputVariables: ["List": "L2"]),
                FlowStep(actionId: "variables.subtract_lists", parameters: ["FirstList": "%L1%", "SecondList": "%L2%", "IgnoreCase": "True"], outputVariables: ["ListDifference": "LDiff"]),
                FlowStep(actionId: "variables.find_common_items", parameters: ["FirstList": "%L1%", "SecondList": "%L2%", "IgnoreCase": "True"], outputVariables: ["CommonItems": "LCommon"]),
                FlowStep(actionId: "variables.filter_list", parameters: ["List": "%L1%", "Operator": "Starts with", "Value": "C"], outputVariables: ["FilteredList": "LFilt"]),
                FlowStep(actionId: "variables.set_list_item", parameters: ["List": "%L1%", "Index": "1", "Value": "Blueberry"]),

                // DataTable actions
                FlowStep(actionId: "variables.create_datatable", parameters: ["Columns": "Name,Score", "RowsJSON": "[[\"Beta\",20],[\"Alpha\",10],[\"Alpha\",10],[\"\",\"\"]]"], outputVariables: ["DataTable": "DT"]),
                FlowStep(actionId: "variables.delete_empty_rows", parameters: ["DataTable": "%DT%"]),
                FlowStep(actionId: "variables.delete_duplicate_rows", parameters: ["DataTable": "%DT%", "IgnoreCase": "False"]),
                FlowStep(actionId: "variables.sort_datatable", parameters: ["DataTable": "%DT%", "Column": "Score", "SortOrder": "Ascending"]),
                FlowStep(actionId: "variables.insert_column", parameters: ["DataTable": "%DT%", "ColumnName": "Tier", "Location": "End of data table", "DefaultValue": "Standard"]),
                FlowStep(actionId: "variables.retrieve_column", parameters: ["DataTable": "%DT%", "Column": "Name"], outputVariables: ["ColumnValues": "ColNames"]),
                FlowStep(actionId: "variables.filter_datatable", parameters: ["DataTable": "%DT%", "Column": "Score", "Operator": "Greater than (>)", "Value": "15"], outputVariables: ["FilteredTable": "DTFilt"]),
                FlowStep(actionId: "variables.delete_column", parameters: ["DataTable": "%DT%", "Column": "Tier"]),
                FlowStep(actionId: "variables.create_datatable", parameters: ["Columns": "Name,Score", "RowsJSON": "[[\"Gamma\",30]]"], outputVariables: ["DataTable": "DT2"]),
                FlowStep(actionId: "variables.merge_datatables", parameters: ["FirstTable": "%DT%", "SecondTable": "%DT2%", "Mode": "Append rows"], outputVariables: ["MergedTable": "DTAppended"]),
                FlowStep(actionId: "variables.create_datatable", parameters: ["Columns": "Note", "RowsJSON": "[[\"n1\"],[\"n2\"]]"], outputVariables: ["DataTable": "DT3"]),
                FlowStep(actionId: "variables.merge_datatables", parameters: ["FirstTable": "%DT%", "SecondTable": "%DT3%", "Mode": "Join side by side"], outputVariables: ["MergedTable": "DTJoined"]),

                // Custom object actions
                FlowStep(actionId: "variables.create_object", parameters: ["InitialJSON": "{\"a\":1,\"b\":2}"], outputVariables: ["CustomObject": "Obj1"]),
                FlowStep(actionId: "variables.remove_property", parameters: ["CustomObject": "%Obj1%", "PropertyName": "a"]),
                FlowStep(actionId: "variables.create_object", parameters: ["InitialJSON": "{\"b\":20,\"c\":3}"], outputVariables: ["CustomObject": "Obj2"]),
                FlowStep(actionId: "variables.merge_objects", parameters: ["FirstObject": "%Obj1%", "SecondObject": "%Obj2%"], outputVariables: ["MergedObject": "ObjMerged"])
            ])
        ])

        let actEngine = FlowExecutionEngine()
        let actRec = await actEngine.runAndWait(flow: actionsFlow)
        #expect(actRec.status == .succeeded)
        #expect(actEngine.logs.contains { $0.severity == .warning && $0.message == "Phase 4 marker" })
        let actVars = Dictionary(uniqueKeysWithValues: actEngine.liveVariables)
        #expect(actVars["CropMid"] == .text("A-99"))
        #expect(actVars["CropMidFound"] == .boolean(true))
        #expect(actVars["CropBefore"] == .text("hello"))
        #expect(actVars["CropAfter"] == .text("world"))
        #expect(actVars["CropMiss"] == .text(""))
        #expect(actVars["CropMissFound"] == .boolean(false))

        #expect(actVars["LDiff"] == .list([.text("Apple"), .text("Cherry")]))
        #expect(actVars["LCommon"] == .list([.text("Banana")]))
        #expect(actVars["LFilt"] == .list([.text("Cherry")]))
        #expect(actVars["L1"] == .list([.text("Apple"), .text("Blueberry"), .text("Cherry")]))

        #expect(actVars["ColNames"] == .list([.text("Alpha"), .text("Beta")]))
        if case .dataTable(let filt) = actVars["DTFilt"] {
            #expect(filt.rows.count == 1 && filt.rows[0][0] == .text("Beta"))
        } else { Issue.record("Expected DTFilt") }
        if case .dataTable(let app) = actVars["DTAppended"] {
            #expect(app.rows.count == 3 && app.rows[2][0] == .text("Gamma"))
        } else { Issue.record("Expected DTAppended") }
        if case .dataTable(let joined) = actVars["DTJoined"] {
            #expect(joined.columns == ["Name", "Score", "Note"])
            #expect(joined.rows.count == 2 && joined.rows[1][2] == .text("n2"))
        } else { Issue.record("Expected DTJoined") }

        #expect(actVars["Obj1"] == .object(["b": .number(2)]))
        #expect(actVars["ObjMerged"] == .object(["b": .number(20), "c": .number(3)]))

        // Robin round-trip for conditionals.if_ui_element + flow.log_message
        let robinFlow = FlowDocument(name: "P4Robin", subflows: [
            Subflow(name: "Main", steps: [
                FlowStep(actionId: "conditionals.if_ui_element", parameters: ["Condition": "Exists", "UIElementId": "SaveBtn"]),
                FlowStep(actionId: "flow.log_message", parameters: ["Message": "Found it", "Severity": "Success"]),
                FlowStep(actionId: "conditionals.end")
            ])
        ])
        let robinText = RobinScriptCodec.serialize(flow: robinFlow)
        let parsed = RobinScriptCodec.parseWithDiagnostics(robinText)
        #expect(parsed.unrecognizedLines.isEmpty)
        #expect(parsed.subflows.first?.steps.map(\.actionId) == ["conditionals.if_ui_element", "flow.log_message", "conditionals.end"])
    }
}
