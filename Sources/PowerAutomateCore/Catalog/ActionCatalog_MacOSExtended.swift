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
    static let macOSAndExtendedActions: [ActionDefinition] = [
        // MARK: Credential Vault (macOS Keychain)
        act("vault.get_credential", "Get credential from Keychain Vault", "Security.GetCredential", .credentialVault, "Load username, password, and notes securely from the Mac Automate Keychain Vault",
            params: [
                p("CredentialName", "Credential name", .credentialName, req: true, placeholder: "ProdDB")
            ],
            outputs: [
                out("Username", "VaultUsername", .text),
                out("Password", "VaultPassword", .text),
                out("Credential", "VaultCredential", .customObject)
            ],
            keys: ["keychain", "secret", "password", "vault", "credential"]),
        act("vault.save_credential", "Save credential to Keychain Vault", "Security.SaveCredential", .credentialVault, "Store or update a named credential securely in the Mac Automate Keychain Vault",
            params: [
                p("CredentialName", "Credential name", .expression, req: true),
                p("Username", "Username", .expression, default: ""),
                p("Password", "Password / secret", .password, default: "", req: true),
                p("Notes", "Notes (optional)", .multilineExpression, default: "")
            ],
            keys: ["keychain", "secret", "password", "vault", "save"]),
        act("vault.delete_credential", "Delete credential from Keychain Vault", "Security.DeleteCredential", .credentialVault, "Remove a named credential from the Mac Automate Keychain Vault",
            params: [
                p("CredentialName", "Credential name", .credentialName, req: true)
            ]),
        act("vault.list_credentials", "List stored credentials", "Security.ListCredentials", .credentialVault, "List credential names saved in the Mac Automate Keychain Vault",
            outputs: [out("CredentialNames", "VaultCredentialNames", .list)]),

        // MARK: FTP / FTPS / SFTP
        act("ftp.list_directory", "List FTP/SFTP directory", "FTP.ListDirectory", .ftp, "List remote files and directories via FTP, FTPS, or SFTP",
            params: [
                p("Protocol", "Protocol", .dropdown([DropdownOption("SFTP"), DropdownOption("FTPS"), DropdownOption("FTP")]), default: "SFTP"),
                p("Host", "Host", .expression, req: true, placeholder: "files.example.com"),
                p("Port", "Port (blank = default)", .expression, default: ""),
                p("RemotePath", "Remote folder path", .expression, default: "/"),
                p("CredentialName", "Keychain credential (optional)", .credentialName, default: ""),
                p("Username", "Username (overrides vault if set)", .expression, default: ""),
                p("Password", "Password (or vault:Name)", .password, default: ""),
                p("SSHKeyPath", "SSH private key path (optional)", .filePath, default: "", when: ParameterCondition("Protocol", in: ["SFTP"]), group: "Advanced")
            ],
            outputs: [out("Files", "RemoteFiles", .list), out("RawListing", "FTPRawListing", .text)]),
        act("ftp.download_file", "Download file via FTP/SFTP", "FTP.DownloadFile", .ftp, "Download a remote file via FTP, FTPS, or SFTP to a local path",
            params: [
                p("Protocol", "Protocol", .dropdown([DropdownOption("SFTP"), DropdownOption("FTPS"), DropdownOption("FTP")]), default: "SFTP"),
                p("Host", "Host", .expression, req: true),
                p("Port", "Port (blank = default)", .expression, default: ""),
                p("RemotePath", "Remote file path", .expression, req: true, placeholder: "/exports/report.csv"),
                p("DestinationPath", "Save to local file path", .saveFilePath, req: true),
                p("CredentialName", "Keychain credential (optional)", .credentialName, default: ""),
                p("Username", "Username", .expression, default: ""),
                p("Password", "Password", .password, default: ""),
                p("SSHKeyPath", "SSH private key path (optional)", .filePath, default: "", when: ParameterCondition("Protocol", in: ["SFTP"]), group: "Advanced")
            ],
            outputs: [out("DownloadedFile", "DownloadedFile", .file)]),
        act("ftp.upload_file", "Upload file via FTP/SFTP", "FTP.UploadFile", .ftp, "Upload a local file via FTP, FTPS, or SFTP",
            params: [
                p("Protocol", "Protocol", .dropdown([DropdownOption("SFTP"), DropdownOption("FTPS"), DropdownOption("FTP")]), default: "SFTP"),
                p("Host", "Host", .expression, req: true),
                p("Port", "Port (blank = default)", .expression, default: ""),
                p("LocalFilePath", "Local file path", .filePath, req: true),
                p("RemotePath", "Remote destination file path", .expression, req: true, placeholder: "/uploads/data.csv"),
                p("CredentialName", "Keychain credential (optional)", .credentialName, default: ""),
                p("Username", "Username", .expression, default: ""),
                p("Password", "Password", .password, default: ""),
                p("SSHKeyPath", "SSH private key path (optional)", .filePath, default: "", when: ParameterCondition("Protocol", in: ["SFTP"]), group: "Advanced")
            ]),
        act("ftp.delete_file", "Delete remote FTP/SFTP file", "FTP.DeleteFile", .ftp, "Delete a file on an FTP, FTPS, or SFTP server",
            params: [
                p("Protocol", "Protocol", .dropdown([DropdownOption("SFTP"), DropdownOption("FTPS"), DropdownOption("FTP")]), default: "SFTP"),
                p("Host", "Host", .expression, req: true),
                p("Port", "Port (blank = default)", .expression, default: ""),
                p("RemotePath", "Remote file path", .expression, req: true),
                p("CredentialName", "Keychain credential (optional)", .credentialName, default: ""),
                p("Username", "Username", .expression, default: ""),
                p("Password", "Password", .password, default: ""),
                p("SSHKeyPath", "SSH private key path (optional)", .filePath, default: "", when: ParameterCondition("Protocol", in: ["SFTP"]), group: "Advanced")
            ]),

        // MARK: Email (Native IMAP)
        act("email.imap_retrieve", "Retrieve emails via IMAP", "Email.RetrieveIMAP", .email, "Connect directly to an IMAP/IMAPS mail server without requiring Apple Mail or Outlook",
            params: [
                p("Protocol", "Protocol", .dropdown([DropdownOption("IMAPS"), DropdownOption("IMAP")]), default: "IMAPS"),
                p("Server", "IMAP server", .expression, req: true, placeholder: "imap.gmail.com"),
                p("Port", "Port", .number, default: "993"),
                p("Mailbox", "Mailbox folder", .expression, default: "INBOX"),
                p("UnreadOnly", "Unread only", .boolean, default: "True"),
                p("MaxMessages", "Max messages", .number, default: "20"),
                p("CredentialName", "Keychain credential (optional)", .credentialName, default: ""),
                p("Username", "Email / username", .expression, default: ""),
                p("Password", "Password / app password", .password, default: "")
            ],
            outputs: [out("RetrievedEmails", "IMAPEmails", .dataTable), out("EmailCount", "IMAPEmailCount", .number)]),

        // MARK: Expanded UI & Browser Automation
        act("ui.wait_for_element", "Wait for UI element", "UIAutomation.WaitForElement", .uiAutomation, "Wait until a captured UI element appears or disappears",
            params: [
                p("UIElementId", "UI element", .uiElement, req: true),
                p("Event", "Wait for element to", .dropdown([DropdownOption("Appear"), DropdownOption("Disappear")]), default: "Appear"),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "30")
            ]),
        act("browser.navigate_action", "Browser Back / Forward / Reload", "WebAutomation.NavigateHistory", .browserAutomation, "Navigate browser history backward, forward, or reload the current page",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Direction", "Navigation action", .dropdown([DropdownOption("Back"), DropdownOption("Forward"), DropdownOption("Reload")]), default: "Reload")
            ]),
        act("browser.hover", "Hover over web page element", "WebAutomation.Hover", .browserAutomation, "Scroll an element into view and dispatch hover/mouseover events",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Selector", "CSS selector", .cssSelector, req: true, placeholder: ".dropdown-menu, #profile")
            ]),
        act("browser.switch_tab", "Switch browser tab", "WebAutomation.SwitchTab", .browserAutomation, "Switch active tab in Safari or Google Chrome by title, URL, or 1-based index",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("MatchMode", "Match by", .dropdown([DropdownOption("Title or URL contains"), DropdownOption("Tab index (1-based)")]), default: "Title or URL contains"),
                p("Target", "Title substring, URL fragment, or index", .expression, req: true)
            ]),
        act("browser.cookies", "Manage browser cookies", "WebAutomation.ManageCookies", .browserAutomation, "Read, set, or clear cookies in the active browser session",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("Operation", "Operation", .dropdown([DropdownOption("Get all cookies"), DropdownOption("Set cookie"), DropdownOption("Clear cookies")]), default: "Get all cookies"),
                p("CookieName", "Cookie name", .expression, default: "", req: true, when: ParameterCondition("Operation", in: ["Set cookie"])),
                p("CookieValue", "Cookie value", .expression, default: "", when: ParameterCondition("Operation", in: ["Set cookie"])),
                p("Domain", "Cookie domain", .expression, default: "", when: ParameterCondition("Operation", in: ["Set cookie"])),
                p("Path", "Cookie path", .expression, default: "/", when: ParameterCondition("Operation", in: ["Set cookie"]))
            ],
            outputs: [out("Cookies", "BrowserCookies", .text)]),

        // MARK: Mac Admin, Hardware, & Finder
        act("macos.defaults_read", "Read macOS default (plist)", "MacOS.DefaultsRead", .macOSNative, "Read a preference key from macOS defaults / plist domains",
            params: [
                p("Domain", "Domain (e.g. com.apple.finder or NSGlobalDomain)", .expression, req: true),
                p("Key", "Preference key", .expression, req: true),
                p("FailIfMissing", "Throw error if missing", .boolean, default: "False")
            ],
            outputs: [out("Value", "DefaultValue", .text), out("Exists", "DefaultExists", .boolean)]),
        act("macos.defaults_write", "Write macOS default (plist)", "MacOS.DefaultsWrite", .macOSNative, "Set a typed preference key via macOS defaults",
            params: [
                p("Domain", "Domain", .expression, req: true),
                p("Key", "Preference key", .expression, req: true),
                p("ValueType", "Type", .dropdown([DropdownOption("String"), DropdownOption("Integer"), DropdownOption("Float"), DropdownOption("Boolean")]), default: "String"),
                p("Value", "Value", .expression, req: true)
            ]),
        act("macos.defaults_delete", "Delete macOS default (plist)", "MacOS.DefaultsDelete", .macOSNative, "Delete a preference key or entire domain via macOS defaults",
            params: [
                p("Domain", "Domain", .expression, req: true),
                p("Key", "Preference key (blank deletes whole domain)", .expression, default: "")
            ]),
        act("macos.launchctl_list", "List launchd services", "MacOS.ListLaunchServices", .macOSNative, "List user LaunchAgents and background services via launchctl",
            params: [
                p("Filter", "Filter by label (optional)", .expression, default: "")
            ],
            outputs: [out("Services", "LaunchServices", .dataTable), out("Labels", "LaunchLabels", .list)]),
        act("macos.launchctl_control", "Control launchd service", "MacOS.ControlLaunchService", .macOSNative, "Kickstart, bootstrap, or bootout a LaunchAgent/service via launchctl",
            params: [
                p("Operation", "Operation", .dropdown([DropdownOption("Kickstart (Restart)"), DropdownOption("Bootstrap (Load & Start)"), DropdownOption("Bootout (Stop & Unload)")]), default: "Kickstart (Restart)"),
                p("Target", "Service label or .plist path", .expression, req: true)
            ]),
        act("macos.trash_item", "Move file/folder to Trash", "MacOS.MoveToTrash", .macOSNative, "Safely move a file or folder into the Finder Trash",
            params: [
                p("Path", "File or folder path", .filePath, req: true)
            ],
            outputs: [out("TrashedFile", "TrashedFile", .file)],
            keys: ["trash", "recycle", "delete", "finder"]),
        act("macos.get_finder_tags", "Get Finder tags", "MacOS.GetFinderTags", .macOSNative, "Read macOS Finder color/keyword tags attached to a file or folder",
            params: [p("Path", "File or folder path", .filePath, req: true)],
            outputs: [out("Tags", "FinderTags", .list)]),
        act("macos.set_finder_tags", "Set Finder tags", "MacOS.SetFinderTags", .macOSNative, "Add, replace, or clear Finder tags on a file or folder",
            params: [
                p("Path", "File or folder path", .filePath, req: true),
                p("Mode", "Mode", .dropdown([DropdownOption("Replace"), DropdownOption("Add"), DropdownOption("Clear")]), default: "Replace"),
                p("Tags", "Tag names (list or comma separated)", .expression, default: "Important", req: true, when: ParameterCondition("Mode", in: ["Replace", "Add"]))
            ]),
        act("macos.wifi_info", "Get Wi-Fi status & SSID", "MacOS.GetWiFiInfo", .macOSNative, "Read current Wi-Fi interface, power state, SSID, RSSI, and link speed",
            outputs: [out("WiFiInfo", "WiFiInfo", .customObject), out("IsConnected", "WiFiConnected", .boolean)]),
        act("macos.set_wifi", "Set Wi-Fi power", "MacOS.SetWiFiPower", .macOSNative, "Turn the Mac's Wi-Fi radio On, Off, or Toggle it",
            params: [
                p("State", "Wi-Fi power", .dropdown([DropdownOption("Toggle"), DropdownOption("On"), DropdownOption("Off")]), default: "Toggle")
            ]),
        act("macos.get_running_apps", "Get running apps & frontmost app", "MacOS.GetRunningApps", .macOSNative, "List running macOS applications and inspect the active frontmost app",
            params: [p("IncludeBackground", "Include background agent processes", .boolean, default: "False")],
            outputs: [out("RunningApps", "RunningApps", .dataTable), out("FrontmostApp", "FrontmostApp", .customObject)]),
        act("macos.activate_app", "Activate / launch application", "MacOS.ActivateApplication", .macOSNative, "Bring a running app to the front by name or bundle ID, optionally launching it",
            params: [
                p("Application", "App name or bundle ID (e.g. Finder, com.apple.Safari)", .expression, req: true),
                p("LaunchIfNotRunning", "Launch if not running", .boolean, default: "True")
            ]),
        act("macos.brightness", "Get or set display brightness", "MacOS.ScreenBrightness", .macOSNative, "Read or set main built-in/Apple display brightness (0.0 to 1.0)",
            params: [
                p("Mode", "Action", .dropdown([DropdownOption("Get"), DropdownOption("Set")]), default: "Get"),
                p("Level", "Brightness (0.0 - 1.0)", .expression, default: "0.75", req: true, when: ParameterCondition("Mode", in: ["Set"]))
            ],
            outputs: [out("Brightness", "DisplayBrightness", .number)]),
        act("macos.focus_status", "Get Focus / Do Not Disturb status", "MacOS.GetFocusStatus", .macOSNative, "Check whether macOS Focus / Do Not Disturb is active and return active mode IDs",
            outputs: [out("IsActive", "FocusActive", .boolean), out("FocusModes", "FocusModes", .list)]),

        // MARK: Apple Productivity Apps (Calendar, Reminders, Notes, Messages)
        act("macos.create_calendar_event", "Create Apple Calendar event", "MacOS.CreateCalendarEvent", .macOSNative, "Add a new event to Apple Calendar via EventKit",
            params: [
                p("Title", "Event title", .expression, req: true),
                p("StartDateTime", "Start date/time (ISO8601 or YYYY-MM-DD HH:mm)", .expression, default: "", req: true),
                p("DurationMinutes", "Duration (minutes)", .number, default: "60"),
                p("Location", "Location (optional)", .expression, default: ""),
                p("Notes", "Notes (optional)", .multilineExpression, default: ""),
                p("CalendarName", "Calendar name (optional)", .expression, default: "")
            ],
            outputs: [out("EventId", "CalendarEventId", .text)]),
        act("macos.list_calendar_events", "List upcoming Calendar events", "MacOS.ListCalendarEvents", .macOSNative, "Fetch upcoming Apple Calendar events over the next N days via EventKit",
            params: [
                p("DaysAhead", "Days ahead", .number, default: "7"),
                p("CalendarName", "Filter calendar name (optional)", .expression, default: "")
            ],
            outputs: [out("CalendarEvents", "CalendarEvents", .dataTable)]),
        act("macos.create_reminder", "Create Apple Reminder", "MacOS.CreateReminder", .macOSNative, "Create a task in Apple Reminders via EventKit",
            params: [
                p("Title", "Reminder title", .expression, req: true),
                p("DueDateTime", "Due date/time (optional, YYYY-MM-DD HH:mm)", .expression, default: ""),
                p("Notes", "Notes (optional)", .multilineExpression, default: ""),
                p("ListName", "Reminder list name (optional)", .expression, default: "")
            ],
            outputs: [out("ReminderId", "ReminderId", .text)]),
        act("macos.list_reminders", "List Apple Reminders", "MacOS.ListReminders", .macOSNative, "Read incomplete or completed tasks from Apple Reminders via EventKit",
            params: [
                p("IncludeCompleted", "Include completed", .boolean, default: "False"),
                p("ListName", "Filter list name (optional)", .expression, default: "")
            ],
            outputs: [out("Reminders", "Reminders", .dataTable)]),
        act("macos.create_note", "Create Apple Note", "MacOS.CreateNote", .macOSNative, "Create a new note in the Apple Notes app",
            params: [
                p("Title", "Title", .expression, req: true),
                p("Body", "Note body", .multilineExpression, req: true),
                p("Folder", "Notes folder", .expression, default: "Notes")
            ]),
        act("macos.search_notes", "Search Apple Notes", "MacOS.SearchNotes", .macOSNative, "Search Apple Notes by title or body content",
            params: [
                p("Query", "Search query (blank lists recent)", .expression, default: ""),
                p("MaxResults", "Max results", .number, default: "25")
            ],
            outputs: [out("Notes", "FoundNotes", .dataTable)]),
        act("macos.send_imessage", "Send iMessage", "MacOS.SendIMessage", .macOSNative, "Send an iMessage via the macOS Messages app",
            params: [
                p("Recipient", "Recipient phone number or Apple ID", .expression, req: true),
                p("Message", "Message text", .multilineExpression, req: true)
            ]),

        // MARK: Vision Region OCR, Barcodes/QR, & Audio Speech Transcription
        act("ocr.extract_region", "Extract screen region with OCR", "OCR.ExtractRegion", .ocr, "Capture a screen rectangle (with interactive picker) and extract text via Apple Vision",
            params: [
                p("RegionX", "X", .expression, default: "0", req: true),
                p("RegionY", "Y", .expression, default: "0", req: true),
                p("RegionWidth", "Width", .expression, default: "600", req: true),
                p("RegionHeight", "Height", .expression, default: "300", req: true),
                p("RecognitionLevel", "Recognition accuracy", .dropdown([DropdownOption("Accurate"), DropdownOption("Fast")]), default: "Accurate")
            ],
            outputs: [out("OCRText", "RegionOCRText", .text)]),
        act("ocr.scan_barcodes", "Scan QR codes & barcodes", "OCR.ScanBarcodes", .ocr, "Detect QR codes and standard barcodes from an image file, captured image, or screen",
            params: [
                p("Source", "Input source", .dropdown([DropdownOption("Image file on disk"), DropdownOption("Captured image asset"), DropdownOption("Primary screen capture")]), default: "Image file on disk"),
                p("FilePath", "Image file path", .filePath, req: true, when: ParameterCondition("Source", in: ["Image file on disk"])),
                p("ImageId", "Image asset", .imageAsset, req: true, when: ParameterCondition("Source", in: ["Captured image asset"]))
            ],
            outputs: [out("Barcodes", "DetectedBarcodes", .dataTable), out("FirstPayload", "FirstBarcode", .text)]),
        act("macos.transcribe_audio", "Transcribe audio file (Speech)", "MacOS.TranscribeAudio", .macOSNative, "Transcribe audio (.m4a, .wav, .mp3) to text using macOS Speech Recognition",
            params: [
                p("FilePath", "Audio file path", .filePath, req: true),
                p("Locale", "Locale (optional, e.g. en-US)", .expression, default: ""),
                p("OnDeviceOnly", "Require on-device recognition", .boolean, default: "False")
            ],
            outputs: [out("Transcript", "AudioTranscript", .text)])
    ]
}
