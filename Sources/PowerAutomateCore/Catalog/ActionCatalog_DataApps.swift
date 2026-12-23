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

extension ActionCatalog {
    static let dataAppActions: [ActionDefinition] = [
        // MARK: HTTP
        act("http.invoke", "Invoke web service", "Web.InvokeWebService", .http, "Send an HTTP/REST request (GET, POST, PUT, PATCH, DELETE) and read response",
            params: [
                p("URL", "URL", .expression, req: true, placeholder: "https://api.example.com/v1/items"),
                p("Method", "Method", .dropdown([DropdownOption("GET"), DropdownOption("POST"), DropdownOption("PUT"), DropdownOption("PATCH"), DropdownOption("DELETE"), DropdownOption("HEAD")]), default: "GET"),
                p("ContentType", "Content type", .expression, default: "application/json"),
                p("Headers", "Custom headers (Key: Value per line or JSON)", .multilineExpression, default: ""),
                p("Body", "Request body", .multilineExpression, default: "", when: ParameterCondition("Method", in: ["POST", "PUT", "PATCH", "DELETE"])),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "30", group: "Advanced"),
                p("FollowRedirects", "Follow redirects", .boolean, default: "True", group: "Advanced")
            ],
            outputs: [
                out("WebServiceResponse", "WebServiceResponse", .text),
                out("ResponseHeaders", "ResponseHeaders", .customObject),
                out("StatusCode", "StatusCode", .number)
            ]),
        act("http.download", "Download from web", "Web.DownloadFromWeb", .http, "Download a file or text directly from a URL to disk",
            params: [
                p("URL", "URL", .expression, req: true),
                p("DestinationPath", "Save to file path", .saveFilePath, req: true),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "60")
            ],
            outputs: [out("DownloadedFile", "DownloadedFile", .file)]),

        // MARK: Browser Automation
        act("browser.launch", "Launch new browser", "WebAutomation.LaunchBrowser", .browserAutomation, "Open a URL in Built-in Automated Browser (WKWebView), Safari, or Google Chrome",
            params: [
                p("BrowserType", "Browser", .dropdown([DropdownOption("Built-in WebView"), DropdownOption("Safari"), DropdownOption("Google Chrome")]), default: "Built-in WebView"),
                p("InitialURL", "Initial URL", .expression, default: "https://example.com", req: true),
                p("ShowWindow", "Show browser window (Built-in WebView)", .boolean, default: "True", when: ParameterCondition("BrowserType", in: ["Built-in WebView"]))
            ],
            outputs: [out("Browser", "Browser", .browserInstance)]),
        act("browser.attach", "Attach to running browser", "WebAutomation.AttachToBrowser", .browserAutomation, "Attach to an existing Safari or Google Chrome tab by foreground tab, title, or URL",
            params: [
                p("BrowserType", "Browser", .dropdown([DropdownOption("Safari"), DropdownOption("Google Chrome")]), default: "Safari"),
                p("AttachMode", "Attach to running browser", .dropdown([DropdownOption("Foreground tab"), DropdownOption("By title or URL")]), default: "Foreground tab"),
                p("Target", "Tab title or URL (contains)", .expression, req: true, when: ParameterCondition("AttachMode", in: ["By title or URL"]))
            ],
            outputs: [out("Browser", "Browser", .browserInstance)]),
        act("browser.go_to", "Go to web page", "WebAutomation.GoToWebPage", .browserAutomation, "Navigate the active browser instance to a URL",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("URL", "URL", .expression, req: true)
            ]),
        act("browser.click_link", "Click link on web page", "WebAutomation.Click", .browserAutomation, "Click a link or element matching a CSS selector",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Selector", "CSS selector", .cssSelector, req: true, placeholder: "a.submit-btn, #login")
            ]),
        act("browser.populate_field", "Populate text field on web page", "WebAutomation.PopulateTextField", .browserAutomation, "Set value and dispatch input/change events on a web input element",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Selector", "CSS selector", .cssSelector, req: true, placeholder: "input[name='q']"),
                p("Text", "Text", .multilineExpression, req: true)
            ]),
        act("browser.press_button", "Press button on web page", "WebAutomation.PressButton", .browserAutomation, "Trigger click on a web page button matching a CSS selector",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Selector", "CSS selector", .cssSelector, req: true, placeholder: "button[type='submit']")
            ]),
        act("browser.select_dropdown", "Set drop-down list value on web page", "WebAutomation.SetDropDownListValue", .browserAutomation, "Select an option in an HTML <select> element by value or text",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Selector", "CSS selector", .cssSelector, req: true),
                p("OptionValue", "Option value or label", .expression, req: true)
            ]),
        act("browser.get_details", "Get details of web page", "WebAutomation.GetDetailsOfWebPage", .browserAutomation, "Get URL, Title, HTML source, or visible text of the active web page",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Detail", "Retrieve", .dropdown([DropdownOption("Web page title"), DropdownOption("Current URL"), DropdownOption("Web page text"), DropdownOption("Web page HTML source")]), default: "Web page title")
            ],
            outputs: [out("WebPageProperty", "WebPageProperty", .text)]),
        act("browser.get_element_details", "Get details of element on web page", "WebAutomation.GetDetailsOfElement", .browserAutomation, "Read textContent, value, or attribute of a CSS-matched DOM element",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Selector", "CSS selector", .cssSelector, req: true),
                p("Attribute", "Attribute (textContent, value, href, innerHTML, ...)", .expression, default: "textContent")
            ],
            outputs: [out("AttributeValue", "ElementAttributeValue", .text)]),
        act("browser.extract_data", "Extract data from web page", "WebAutomation.ExtractData", .browserAutomation, "Extract structured list, multi-column records, or paginated HTML tables via CSS selectors",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("RowSelector", "Row / element CSS selector", .cssSelector, default: "table tr", req: true),
                p("ColumnSelectors", "Column child CSS selectors (comma separated, optional)", .expression, default: "", placeholder: ".title, .price", group: "Advanced"),
                p("NextPageSelector", "Next page button CSS selector (optional)", .cssSelector, default: "", placeholder: "a.next-page", group: "Advanced"),
                p("MaxPages", "Max pages to scrape", .number, default: "1", group: "Advanced")
            ],
            outputs: [out("DataFromWebPage", "DataFromWebPage", .dataTable)]),
        act("browser.run_js", "Execute JavaScript function on web page", "WebAutomation.ExecuteJavascript", .browserAutomation, "Run custom JavaScript inside the browser page and return result",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Script", "JavaScript function / script", .code(language: "javascript"), default: "return document.title;", req: true)
            ],
            outputs: [out("Result", "JSWebResult", .text)]),
        act("browser.wait_content", "Wait for web page content", "WebAutomation.WaitForContent", .browserAutomation, "Wait until text or a CSS selector appears on the web page",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Mode", "Wait for", .dropdown([DropdownOption("Text"), DropdownOption("CSS selector")]), default: "Text"),
                p("Target", "Text or CSS selector", .expression, req: true),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "30")
            ]),
        act("browser.screenshot", "Take screenshot of web page", "WebAutomation.TakeScreenshot", .browserAutomation, "Capture a PNG snapshot of the Built-in WebView page",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("SaveToFile", "Save to file path (optional)", .saveFilePath, default: "")
            ],
            outputs: [out("WebScreenshot", "WebScreenshot", .image)]),
        act("browser.close", "Close web browser", "WebAutomation.CloseWebBrowser", .browserAutomation, "Close an active browser automation session",
            params: [p("Browser", "Browser instance", .expression, default: "%Browser%", req: true)]),

        // MARK: Excel
        act("excel.launch", "Launch Excel", "Excel.Launch", .excel, "Create a new workbook or open an existing .xlsx or .csv workbook",
            params: [
                p("LaunchMode", "Launch Excel", .dropdown([DropdownOption("With a blank document"), DropdownOption("And open the following document")]), default: "And open the following document"),
                p("DocumentPath", "Document path (.xlsx or .csv)", .filePath, req: true, when: ParameterCondition("LaunchMode", in: ["And open the following document"]))
            ],
            outputs: [out("ExcelInstance", "ExcelInstance", .excelInstance)]),
        act("excel.read", "Read from Excel worksheet", "Excel.ReadFromExcel", .excel, "Read a cell, range, or entire active worksheet into a DataTable or value",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("RetrieveMode", "Retrieve", .dropdown([DropdownOption("All available values from worksheet"), DropdownOption("The value of a single cell"), DropdownOption("Values from a range of cells")]), default: "All available values from worksheet"),
                p("StartColumn", "Start column (1-based or A)", .expression, default: "1", when: ParameterCondition("RetrieveMode", in: ["The value of a single cell", "Values from a range of cells"])),
                p("StartRow", "Start row (1-based)", .expression, default: "1", when: ParameterCondition("RetrieveMode", in: ["The value of a single cell", "Values from a range of cells"])),
                p("EndColumn", "End column", .expression, default: "5", when: ParameterCondition("RetrieveMode", in: ["Values from a range of cells"])),
                p("EndRow", "End row", .expression, default: "10", when: ParameterCondition("RetrieveMode", in: ["Values from a range of cells"])),
                p("FirstLineHeaders", "First line of range contains column names", .boolean, default: "True")
            ],
            outputs: [out("ExcelData", "ExcelData", .any)]),
        act("excel.write", "Write to Excel worksheet", "Excel.WriteToExcel", .excel, "Write a scalar value, List, or DataTable into an Excel worksheet",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("ValueToWrite", "Value to write", .expression, req: true),
                p("Column", "Column (1-based or A)", .expression, default: "1", req: true),
                p("Row", "Row (1-based)", .expression, default: "1", req: true)
            ]),
        act("excel.get_first_free", "Get first free column/row from Excel worksheet", "Excel.GetFirstFreeColumnRow", .excel, "Find the next empty 1-based column and row indices in the active worksheet",
            params: [p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true)],
            outputs: [out("FirstFreeColumn", "FirstFreeColumn", .number), out("FirstFreeRow", "FirstFreeRow", .number)]),
        act("excel.add_worksheet", "Add new worksheet", "Excel.AddWorksheet", .excel, "Add a new sheet tab to the workbook and make it active",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("Name", "New worksheet name", .expression, req: true)
            ]),
        act("excel.set_active_worksheet", "Set active Excel worksheet", "Excel.SetActiveWorksheet", .excel, "Switch the active sheet by name or 1-based index",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("NameOrIndex", "Worksheet name or 1-based index", .expression, req: true)
            ]),
        act("excel.insert_row", "Insert row into Excel worksheet", "Excel.InsertRow", .excel, "Insert an empty row above a 1-based row index",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("RowIndex", "Row index (1-based)", .expression, default: "1", req: true)
            ]),
        act("excel.delete_row", "Delete row from Excel worksheet", "Excel.DeleteRow", .excel, "Delete a 1-based row from the active worksheet",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("RowIndex", "Row index (1-based)", .expression, default: "1", req: true)
            ]),
        act("excel.save", "Save Excel", "Excel.SaveExcel", .excel, "Save the workbook as .xlsx or .csv",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("SaveMode", "Save mode", .dropdown([DropdownOption("Save document"), DropdownOption("Save document as")]), default: "Save document as"),
                p("DocumentPath", "Document path (.xlsx or .csv)", .saveFilePath, req: true, when: ParameterCondition("SaveMode", in: ["Save document as"]))
            ]),
        act("excel.close", "Close Excel", "Excel.CloseExcel", .excel, "Close the Excel workbook session (optionally saving changes)",
            params: [
                p("ExcelInstance", "Excel instance", .expression, default: "%ExcelInstance%", req: true),
                p("BeforeClosing", "Before closing Excel", .dropdown([DropdownOption("Do not save document"), DropdownOption("Save document")]), default: "Do not save document")
            ]),

        // MARK: Email
        act("email.send", "Send email", "Email.SendEmail", .email, "Send email via macOS Mail.app, Microsoft Outlook, or SMTP/curl",
            params: [
                p("Provider", "Send via", .dropdown([DropdownOption("Apple Mail"), DropdownOption("Microsoft Outlook"), DropdownOption("SMTP Server")]), default: "Apple Mail"),
                p("SMTPServer", "SMTP server (e.g. smtps://smtp.gmail.com:465)", .expression, req: true, when: ParameterCondition("Provider", in: ["SMTP Server"])),
                p("Username", "Username / From email", .expression, req: true, when: ParameterCondition("Provider", in: ["SMTP Server"])),
                p("Password", "Password / App password", .password, when: ParameterCondition("Provider", in: ["SMTP Server"])),
                p("To", "To (comma separated)", .expression, req: true),
                p("Subject", "Subject", .expression, req: true),
                p("Body", "Body", .multilineExpression, req: true),
                p("Attachment", "Attachment path (optional)", .filePath, default: "")
            ]),
        act("email.retrieve", "Retrieve email messages", "Email.RetrieveEmails", .email, "Retrieve recent messages from Apple Mail or Microsoft Outlook via AppleEvents",
            params: [
                p("Client", "Mail client", .dropdown([DropdownOption("Apple Mail"), DropdownOption("Microsoft Outlook")]), default: "Apple Mail"),
                p("Mailbox", "Mailbox / Folder", .expression, default: "INBOX"),
                p("MaxMessages", "Max messages", .number, default: "15"),
                p("UnreadOnly", "Unread only", .boolean, default: "False")
            ],
            outputs: [out("RetrievedEmails", "RetrievedEmails", .dataTable)]),

        // MARK: PDF
        act("pdf.extract_text", "Extract text from PDF", "Pdf.ExtractText", .pdf, "Extract text from all or selected pages of a PDF using PDFKit",
            params: [
                p("FilePath", "PDF file", .filePath, req: true),
                p("PageSelection", "Extract pages", .dropdown([DropdownOption("All"), DropdownOption("Range")]), default: "All"),
                p("PageRange", "Pages (e.g. 1-3,5)", .expression, default: "1", when: ParameterCondition("PageSelection", in: ["Range"])),
                p("Password", "PDF password (optional or vault:Name)", .password, default: "", group: "Advanced")
            ],
            outputs: [out("ExtractedPDFText", "ExtractedPDFText", .text)]),
        act("pdf.extract_images", "Extract images from PDF", "Pdf.ExtractImages", .pdf, "Render PDF pages as PNG images into a destination folder",
            params: [
                p("FilePath", "PDF file", .filePath, req: true),
                p("DestinationFolder", "Destination folder", .folderPath, req: true),
                p("FilePrefix", "Image file prefix", .expression, default: "page_"),
                p("Password", "PDF password (optional or vault:Name)", .password, default: "", group: "Advanced")
            ],
            outputs: [out("ExtractedImages", "ExtractedPDFImages", .list)]),
        act("pdf.extract_pages", "Extract PDF file pages to new PDF file", "Pdf.ExtractPages", .pdf, "Extract specific pages (e.g. 1-2,4) into a new PDF file",
            params: [
                p("FilePath", "Source PDF file", .filePath, req: true),
                p("PageRange", "Pages (1-based, e.g. 1-3,5)", .expression, default: "1", req: true),
                p("DestinationPath", "Extracted PDF file path", .saveFilePath, req: true),
                p("Password", "PDF password (optional or vault:Name)", .password, default: "", group: "Advanced")
            ],
            outputs: [out("ExtractedPDFFile", "ExtractedPDFFile", .file)]),
        act("pdf.merge", "Merge PDF files", "Pdf.MergeFiles", .pdf, "Merge multiple PDF files into a single PDF document",
            params: [
                p("SourceFiles", "PDF files (newline/comma separated or %List%)", .multilineExpression, req: true),
                p("DestinationPath", "Merged PDF path", .saveFilePath, req: true),
                p("Password", "PDF password (optional or vault:Name)", .password, default: "", group: "Advanced")
            ],
            outputs: [out("MergedPDFFile", "MergedPDFFile", .file)]),
        act("pdf.page_count", "Get PDF page count", "Pdf.GetPageCount", .pdf, "Return the total number of pages in a PDF document",
            params: [
                p("FilePath", "PDF file", .filePath, req: true),
                p("Password", "PDF password (optional or vault:Name)", .password, default: "", group: "Advanced")
            ],
            outputs: [out("PageCount", "PDFPageCount", .number)]),

        // MARK: OCR
        act("ocr.extract_text", "Extract text with OCR", "OCR.ExtractTextWithOCR", .ocr, "Recognize text from an image file, captured image asset, or screen using macOS Vision",
            params: [
                p("Source", "OCR source", .dropdown([DropdownOption("Image file on disk"), DropdownOption("Captured image asset"), DropdownOption("Entire primary screen")]), default: "Image file on disk"),
                p("FilePath", "Image file path", .filePath, req: true, when: ParameterCondition("Source", in: ["Image file on disk"])),
                p("ImageId", "Image asset", .imageAsset, req: true, when: ParameterCondition("Source", in: ["Captured image asset"])),
                p("RecognitionLevel", "Recognition accuracy", .dropdown([DropdownOption("Accurate"), DropdownOption("Fast")]), default: "Accurate")
            ],
            outputs: [out("OCRText", "OCRText", .text)]),
        act("ocr.wait_for_text", "Wait for text on screen (OCR)", "OCR.WaitForTextOnScreen", .ocr, "Poll screen using macOS Vision OCR until target text appears",
            params: [
                p("TextToFind", "Text to wait for", .expression, req: true),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "20")
            ],
            outputs: [out("FoundX", "FoundTextX", .number), out("FoundY", "FoundTextY", .number)]),

        // MARK: Cryptography
        act("crypto.encrypt_text", "Encrypt text with AES", "Cryptography.EncryptTextWithAES", .cryptography, "Encrypt text with AES-256-GCM using a password key",
            params: [
                p("Text", "Text to encrypt", .multilineExpression, req: true),
                p("Key", "Encryption key", .password, req: true)
            ],
            outputs: [out("EncryptedText", "EncryptedText", .text)]),
        act("crypto.decrypt_text", "Decrypt text with AES", "Cryptography.DecryptTextWithAES", .cryptography, "Decrypt AES-256-GCM encrypted Base64 text using the password key",
            params: [
                p("EncryptedText", "Text to decrypt (Base64)", .multilineExpression, req: true),
                p("Key", "Decryption key", .password, req: true)
            ],
            outputs: [out("DecryptedText", "DecryptedText", .text)]),
        act("crypto.encrypt_file", "Encrypt from file with AES", "Cryptography.EncryptFromFileWithAES", .cryptography, "Encrypt a file on disk using AES-256-GCM",
            params: [
                p("SourceFile", "File to encrypt", .filePath, req: true),
                p("DestinationFile", "Encrypted file path", .saveFilePath, req: true),
                p("Key", "Encryption key", .password, req: true)
            ]),
        act("crypto.decrypt_file", "Decrypt to file with AES", "Cryptography.DecryptToFileWithAES", .cryptography, "Decrypt an AES-256-GCM encrypted file back to plaintext",
            params: [
                p("SourceFile", "Encrypted file", .filePath, req: true),
                p("DestinationFile", "Decrypted file path", .saveFilePath, req: true),
                p("Key", "Decryption key", .password, req: true)
            ]),
        act("crypto.hash_text", "Hash text", "Cryptography.HashText", .cryptography, "Compute SHA256, SHA384, SHA512, or MD5 digest of text",
            params: [
                p("Algorithm", "Hash algorithm", .dropdown([DropdownOption("SHA256"), DropdownOption("SHA384"), DropdownOption("SHA512"), DropdownOption("MD5")]), default: "SHA256"),
                p("Text", "Text to hash", .multilineExpression, req: true)
            ],
            outputs: [out("HashedText", "HashedText", .text)]),
        act("crypto.hash_file", "Hash from file", "Cryptography.HashFromFile", .cryptography, "Compute cryptographic digest of a file",
            params: [
                p("Algorithm", "Hash algorithm", .dropdown([DropdownOption("SHA256"), DropdownOption("SHA384"), DropdownOption("SHA512"), DropdownOption("MD5")]), default: "SHA256"),
                p("FilePath", "File path", .filePath, req: true)
            ],
            outputs: [out("HashedText", "FileHash", .text)]),
        act("crypto.hmac_text", "Hash text with key", "Cryptography.HashTextWithKey", .cryptography, "Compute HMAC-SHA256 or HMAC-SHA512 signature for text",
            params: [
                p("Algorithm", "Algorithm", .dropdown([DropdownOption("HMAC-SHA256"), DropdownOption("HMAC-SHA512")]), default: "HMAC-SHA256"),
                p("Text", "Text", .multilineExpression, req: true),
                p("Key", "Secret key", .password, req: true)
            ],
            outputs: [out("HashedText", "HMACHash", .text)]),

        // MARK: XML
        act("xml.read_file", "Read XML from file", "XML.ReadFromFile", .xml, "Load an XML file into an XML Document variable",
            params: [p("FilePath", "XML file path", .filePath, req: true)],
            outputs: [out("XmlDocument", "XmlDocument", .xmlNode)]),
        act("xml.write_file", "Write XML to file", "XML.WriteToFile", .xml, "Write an XML Document string formatted cleanly to a file",
            params: [
                p("XmlDocument", "XML document", .multilineExpression, default: "%XmlDocument%", req: true),
                p("FilePath", "File path", .saveFilePath, req: true)
            ]),
        act("xml.execute_xpath", "Execute XPath expression", "XML.ExecuteXPathQuery", .xml, "Evaluate an XPath query on an XML document",
            params: [
                p("XmlDocument", "XML document", .multilineExpression, default: "%XmlDocument%", req: true),
                p("XPath", "XPath query", .expression, req: true, placeholder: "//book/title")
            ],
            outputs: [out("XPathResults", "XPathResults", .list)]),
        act("xml.get_attribute", "Get XML element attribute", "XML.GetAttribute", .xml, "Read an attribute value from an XML node matched by XPath",
            params: [
                p("XmlDocument", "XML document", .multilineExpression, default: "%XmlDocument%", req: true),
                p("XPath", "XPath query", .expression, req: true),
                p("AttributeName", "Attribute name", .expression, req: true)
            ],
            outputs: [out("AttributeValue", "XmlAttributeValue", .text)]),
        act("xml.set_attribute", "Set XML element attribute", "XML.SetAttribute", .xml, "Set or update an attribute on an XML node matched by XPath",
            params: [
                p("XmlDocument", "XML document", .multilineExpression, default: "%XmlDocument%", req: true),
                p("XPath", "XPath query", .expression, req: true),
                p("AttributeName", "Attribute name", .expression, req: true),
                p("AttributeValue", "Value", .expression, req: true)
            ],
            outputs: [out("UpdatedXml", "XmlDocument", .xmlNode)]),
        act("xml.get_value", "Get XML element value", "XML.GetElementValue", .xml, "Read text content of the first XML element matched by XPath",
            params: [
                p("XmlDocument", "XML document", .multilineExpression, default: "%XmlDocument%", req: true),
                p("XPath", "XPath query", .expression, req: true)
            ],
            outputs: [out("ElementValue", "XmlElementValue", .text)]),
        act("xml.set_value", "Set XML element value", "XML.SetElementValue", .xml, "Modify text content of XML element(s) matched by XPath",
            params: [
                p("XmlDocument", "XML document", .multilineExpression, default: "%XmlDocument%", req: true),
                p("XPath", "XPath query", .expression, req: true),
                p("Value", "Value", .expression, req: true)
            ],
            outputs: [out("UpdatedXml", "XmlDocument", .xmlNode)]),

        // MARK: Terminal
        act("terminal.open", "Open terminal session", "TerminalEmulation.OpenSession", .terminal, "Start an interactive persistent shell or SSH terminal session",
            params: [
                p("Mode", "Connection", .dropdown([DropdownOption("Local Shell (/bin/zsh)"), DropdownOption("SSH")]), default: "Local Shell (/bin/zsh)"),
                p("Host", "SSH Host (user@host)", .expression, req: true, when: ParameterCondition("Mode", in: ["SSH"])),
                p("WorkingDirectory", "Initial working folder", .folderPath, default: "")
            ],
            outputs: [out("TerminalSession", "TerminalSession", .terminalSession)]),
        act("terminal.run_command", "Run command in terminal session", "TerminalEmulation.RunCommand", .terminal, "Execute a command inside an open terminal session and read output",
            params: [
                p("TerminalSession", "Terminal session", .expression, default: "%TerminalSession%", req: true),
                p("Command", "Command", .expression, req: true)
            ],
            outputs: [out("Output", "TerminalOutput", .text), out("ExitCode", "TerminalExitCode", .number)]),
        act("terminal.close", "Close terminal session", "TerminalEmulation.CloseSession", .terminal, "Terminate an open terminal session",
            params: [p("TerminalSession", "Terminal session", .expression, default: "%TerminalSession%", req: true)]),

        // MARK: Database (SQLite)
        act("db.open_sqlite", "Open SQL connection", "Database.OpenSQLConnection", .database, "Open or create a local SQLite database file",
            params: [
                p("DatabasePath", "SQLite database file path (.sqlite / .db)", .saveFilePath, req: true, placeholder: "~/Documents/app.db")
            ],
            outputs: [out("SQLConnection", "SQLConnection", .sqlConnection)]),
        act("db.execute_sql", "Execute SQL statement", "Database.ExecuteSQL", .database, "Execute a SQL query or parameterized statement and return results as a DataTable",
            params: [
                p("SQLConnection", "SQL connection", .expression, default: "%SQLConnection%", req: true),
                p("SQLStatement", "SQL statement", .code(language: "sql"), req: true, placeholder: "SELECT * FROM items WHERE id = ?;"),
                p("ParametersJSON", "Bind parameters (%List% or JSON array for ? placeholders)", .multilineExpression, default: "[]", group: "Advanced")
            ],
            outputs: [out("QueryResult", "QueryResult", .dataTable), out("AffectedRows", "AffectedRows", .number)]),
        act("db.transaction", "SQL transaction", "Database.Transaction", .database, "Begin, commit, or roll back a SQLite database transaction",
            params: [
                p("SQLConnection", "SQL connection", .expression, default: "%SQLConnection%", req: true),
                p("Operation", "Operation", .dropdown([DropdownOption("Begin"), DropdownOption("Commit"), DropdownOption("Rollback")]), default: "Begin")
            ]),
        act("db.close", "Close SQL connection", "Database.CloseConnection", .database, "Close an open SQLite database connection",
            params: [p("SQLConnection", "SQL connection", .expression, default: "%SQLConnection%", req: true)]),

        // MARK: macOS Native Integrations
        act("macos.speak", "Speak text", "MacOS.SpeakText", .macOSNative, "Speak text aloud via macOS Speech Synthesis (NSSpeechSynthesizer / say)",
            params: [
                p("Text", "Text to speak", .multilineExpression, req: true),
                p("WaitUntilDone", "Wait until finished speaking", .boolean, default: "True")
            ]),
        act("macos.spotlight", "Spotlight search (mdfind)", "MacOS.SpotlightSearch", .macOSNative, "Query macOS Spotlight index instantaneously via mdfind",
            params: [
                p("Query", "Search query", .expression, req: true),
                p("FolderScope", "Limit to folder (optional)", .folderPath, default: ""),
                p("MaxResults", "Max results", .number, default: "50")
            ],
            outputs: [out("Results", "SpotlightResults", .list)]),
        act("macos.dark_mode", "Set Dark Mode", "MacOS.SetDarkMode", .macOSNative, "Switch macOS System Appearance between Light, Dark, or Toggle",
            params: [
                p("Mode", "Appearance", .dropdown([DropdownOption("Toggle"), DropdownOption("Dark"), DropdownOption("Light")]), default: "Toggle")
            ]),
        act("macos.battery_info", "Get battery & hardware status", "MacOS.GetBatteryStatus", .macOSNative, "Read current Mac battery percentage, power source, and thermal/CPU stats",
            outputs: [out("BatteryInfo", "BatteryInfo", .customObject)]),
        act("macos.reveal_in_finder", "Reveal in Finder", "MacOS.RevealInFinder", .macOSNative, "Highlight a file or folder inside a Finder window",
            params: [
                p("Path", "File or folder path", .filePath, req: true)
            ]),
        act("macos.open_url", "Open URL in default browser", "MacOS.OpenURL", .macOSNative, "Open a web link or URL scheme in its default macOS handler",
            params: [
                p("URL", "URL to open", .expression, default: "https://", req: true)
            ]),

        // MARK: AI Builder
        act("ai.ocr_extract", "Extract document/image with AI OCR", "AI.ExtractWithGeminiOCR", .aiBuilder, "Extract text or structured JSON fields from images, PDFs, or screen captures using a configured vision model",
            params: [
                p("Source", "Input source", .dropdown([DropdownOption("Image or PDF file on disk"), DropdownOption("Captured image asset"), DropdownOption("Primary screen capture")]), default: "Image or PDF file on disk"),
                p("FilePath", "Image or PDF path", .filePath, req: true, when: ParameterCondition("Source", in: ["Image or PDF file on disk"])),
                p("ImageId", "Image asset", .imageAsset, req: true, when: ParameterCondition("Source", in: ["Captured image asset"])),
                p("Prompt", "Extraction instructions", .multilineExpression, default: "Extract all text accurately, preserving layout and tables.", req: true),
                p("OutputFormat", "Output format", .dropdown([DropdownOption("Plain text"), DropdownOption("Structured JSON object")]), default: "Plain text"),
                p("Provider", "AI provider", .dropdown(aiProviderOptions), default: "auto", group: "Advanced"),
                p("Model", "Model", .aiModel, default: "", placeholder: "Leave blank for Settings default", group: "Advanced")
            ],
            outputs: [out("ExtractedText", "AIOCRText", .text), out("StructuredData", "AIOCRData", .customObject)],
            keys: ["ai", "ocr", "vision", "pdf", "invoice"]),
        act("ai.prompt", "Run AI prompt", "AI.RunPrompt", .aiBuilder, "Generate text or structured JSON with your configured AI provider",
            params: [
                p("Prompt", "Prompt", .multilineExpression, req: true),
                p("SystemInstruction", "System instruction (optional)", .multilineExpression, default: "", group: "Advanced"),
                p("AttachmentPath", "Optional image/PDF attachment path", .filePath, default: ""),
                p("ReturnJSON", "Force JSON response", .boolean, default: "False"),
                p("Provider", "AI provider", .dropdown(aiProviderOptions), default: "auto", group: "Advanced"),
                p("Model", "Model", .aiModel, default: "", placeholder: "Leave blank for Settings default", group: "Advanced")
            ],
            outputs: [out("ResponseText", "AIResponse", .text), out("ResponseJSON", "AIResponseObject", .customObject)],
            keys: ["ai", "llm", "prompt"]),
        act("ai.classify", "Classify text with AI", "AI.ClassifyText", .aiBuilder, "Classify text into one of your specified categories",
            params: [
                p("Text", "Text to classify", .multilineExpression, req: true),
                p("Categories", "Allowed categories (comma separated)", .expression, req: true, placeholder: "Invoice, Receipt, Support, Spam"),
                p("Provider", "AI provider", .dropdown(aiProviderOptions), default: "auto", group: "Advanced"),
                p("Model", "Model", .aiModel, default: "", placeholder: "Leave blank for Settings default", group: "Advanced")
            ],
            outputs: [out("Category", "PredictedCategory", .text), out("Reasoning", "ClassificationReason", .text)],
            keys: ["ai", "category", "classify"]),
        act("ai.summarize", "Summarize text with AI", "AI.SummarizeText", .aiBuilder, "Summarize text or extracted documents into concise prose or bullet points",
            params: [
                p("Text", "Source text", .multilineExpression, req: true),
                p("Style", "Summary style", .dropdown([DropdownOption("Bullet points"), DropdownOption("Executive paragraph"), DropdownOption("Action items")]), default: "Bullet points"),
                p("Provider", "AI provider", .dropdown(aiProviderOptions), default: "auto", group: "Advanced"),
                p("Model", "Model", .aiModel, default: "", placeholder: "Leave blank for Settings default", group: "Advanced")
            ],
            outputs: [out("Summary", "AISummary", .text)],
            keys: ["ai", "summary"]),
        act("ai.locate_on_screen", "Locate UI target on screen with AI", "AI.LocateOnScreen", .aiBuilder, "Find screen X, Y coordinates of a described UI element using multimodal vision",
            params: [
                p("TargetDescription", "Describe UI target", .expression, req: true, placeholder: "The blue Sign In button"),
                p("ClickAction", "After locating", .dropdown([DropdownOption("Return coordinates only"), DropdownOption("Left click"), DropdownOption("Double click"), DropdownOption("Move mouse")]), default: "Return coordinates only"),
                p("Provider", "AI provider", .dropdown(aiProviderOptions), default: "auto", group: "Advanced"),
                p("Model", "Model", .aiModel, default: "", placeholder: "Leave blank for Settings default", group: "Advanced")
            ],
            outputs: [out("FoundX", "FoundAIX", .number), out("FoundY", "FoundAIY", .number), out("Found", "FoundAITarget", .boolean)],
            keys: ["ai", "vision", "locate", "click"])
    ]
}

private let aiProviderOptions: [DropdownOption] = [
    DropdownOption("auto", "Auto (Settings Default / Infer from Model)")
] + AIProvider.allCases.map {
    DropdownOption($0.rawValue, $0.displayName)
}
