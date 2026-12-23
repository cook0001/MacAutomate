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
    static let systemFileUIActions: [ActionDefinition] = [
        // MARK: System
        act("system.wait_for_process", "Wait for process", "System.WaitForProcess", .system, "Wait until a macOS process starts or terminates",
            params: [
                p("ProcessName", "Process name", .expression, req: true, placeholder: "Safari"),
                p("Condition", "Wait for process to", .dropdown([DropdownOption("Start"), DropdownOption("Stop")]), default: "Start"),
                p("TimeoutSeconds", "Timeout (seconds, 0 = forever)", .number, default: "30")
            ],
            outputs: [out("ProcessId", "ProcessId", .number)]),
        act("system.run_application", "Run application", "System.RunApplication", .system, "Launch a macOS app or executable with optional arguments",
            params: [
                p("ApplicationPath", "Application path or name", .filePath, req: true, placeholder: "/System/Applications/TextEdit.app"),
                p("Arguments", "Command line arguments", .expression, default: ""),
                p("WorkingDirectory", "Working folder", .folderPath, default: ""),
                p("AfterLaunch", "After application launch", .dropdown([DropdownOption("Continue immediately"), DropdownOption("Wait for application to complete")]), default: "Continue immediately")
            ],
            outputs: [out("ProcessId", "AppProcessId", .number), out("ExitCode", "AppExitCode", .number)]),
        act("system.terminate_process", "Terminate process", "System.TerminateProcess", .system, "Terminate a running macOS process by name or PID",
            params: [
                p("SpecifyBy", "Specify process by", .dropdown([DropdownOption("Process name"), DropdownOption("Process ID")]), default: "Process name"),
                p("ProcessName", "Process name", .expression, req: true, when: ParameterCondition("SpecifyBy", in: ["Process name"])),
                p("ProcessId", "Process ID", .expression, req: true, when: ParameterCondition("SpecifyBy", in: ["Process ID"])),
                p("Force", "Force terminate (SIGKILL)", .boolean, default: "False")
            ]),
        act("system.ping", "Ping", "System.Ping", .system, "Send ICMP ping to a host and check latency",
            params: [
                p("HostName", "Host name or IP", .expression, default: "1.1.1.1", req: true),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "5")
            ],
            outputs: [out("PingResult", "PingResult", .text), out("RoundTripMs", "RoundTripTimeMs", .number)]),
        act("system.set_env", "Set environment variable", "System.SetEnvironmentVariable", .system, "Set a process-scoped environment variable for this flow",
            params: [
                p("Name", "Variable name", .expression, req: true),
                p("Value", "Value", .expression, req: true)
            ]),
        act("system.get_env", "Get environment variable", "System.GetEnvironmentVariable", .system, "Read an environment variable value",
            params: [p("Name", "Variable name", .expression, req: true)],
            outputs: [out("Value", "EnvironmentVariableValue", .text)]),
        act("system.delete_env", "Delete environment variable", "System.DeleteEnvironmentVariable", .system, "Unset a flow environment variable",
            params: [p("Name", "Variable name", .expression, req: true)]),
        act("system.take_screenshot", "Take screenshot", "System.TakeScreenshot", .system, "Capture the macOS screen or a region to an image or file",
            params: [
                p("Mode", "Capture mode", .dropdown([DropdownOption("Primary screen"), DropdownOption("Region")]), default: "Primary screen"),
                p("RegionX", "X", .expression, default: "0", when: ParameterCondition("Mode", in: ["Region"])),
                p("RegionY", "Y", .expression, default: "0", when: ParameterCondition("Mode", in: ["Region"])),
                p("RegionWidth", "Width", .expression, default: "800", when: ParameterCondition("Mode", in: ["Region"])),
                p("RegionHeight", "Height", .expression, default: "600", when: ParameterCondition("Mode", in: ["Region"])),
                p("SaveToFile", "Save to file path (optional)", .saveFilePath, default: "")
            ],
            outputs: [out("ScreenshotImage", "ScreenshotImage", .image)]),
        act("system.get_system_info", "Get system info", "System.GetSystemInfo", .system, "Retrieve macOS version, hostname, CPU, memory, and architecture",
            outputs: [out("SystemInfo", "SystemInfo", .customObject)]),
        act("system.empty_trash", "Empty Trash", "System.EmptyRecycleBin", .system, "Move Finder Trash items permanently via Finder AppleEvents"),
        act("system.lock_workstation", "Lock workstation", "System.LockWorkstation", .system, "Lock the macOS screen immediately"),
        act("system.sleep", "Sleep Mac or display", "System.Sleep", .system, "Put the display or Mac to sleep immediately using pmset",
            params: [
                p("Target", "Sleep target", .dropdown([DropdownOption("Display only"), DropdownOption("Sleep Mac")]), default: "Display only")
            ]),
        act("system.play_sound", "Play sound", "System.PlaySound", .system, "Play a macOS system alert or audio file",
            params: [
                p("SoundSource", "Source", .dropdown([DropdownOption("System sound"), DropdownOption("Audio file")]), default: "System sound"),
                p("SystemSound", "System sound", .dropdown([DropdownOption("Glass"), DropdownOption("Ping"), DropdownOption("Pop"), DropdownOption("Purr"), DropdownOption("Hero"), DropdownOption("Submarine"), DropdownOption("Basso")]), default: "Glass", when: ParameterCondition("SoundSource", in: ["System sound"])),
                p("FilePath", "Audio file", .filePath, req: true, when: ParameterCondition("SoundSource", in: ["Audio file"]))
            ]),

        // MARK: Workstation
        act("workstation.set_volume", "Set audio volume", "Workstation.SetAudioVolume", .workstation, "Set macOS output audio volume (0 to 100) or mute",
            params: [
                p("Volume", "Volume (0-100)", .expression, default: "50", req: true),
                p("Muted", "Muted", .boolean, default: "False")
            ]),
        act("workstation.get_volume", "Get audio volume", "Workstation.GetAudioVolume", .workstation, "Read current macOS output audio volume (0 to 100)",
            outputs: [out("Volume", "AudioVolume", .number)]),
        act("workstation.show_desktop", "Show desktop", "Workstation.ShowDesktop", .workstation, "Hide visible applications to reveal the macOS desktop"),
        act("workstation.get_screen_resolution", "Get screen resolution", "Workstation.GetScreenResolution", .workstation, "Get main display width, height, and backing scale factor",
            outputs: [out("ScreenInfo", "ScreenInfo", .customObject)]),

        // MARK: Scripting
        act("scripting.shell", "Run shell script", "Scripting.RunShellScript", .scripting, "Execute a zsh or bash script and capture stdout/stderr/exit code",
            params: [
                p("Shell", "Shell", .dropdown([DropdownOption("/bin/zsh"), DropdownOption("/bin/bash"), DropdownOption("/bin/sh")]), default: "/bin/zsh"),
                p("Script", "Shell script", .code(language: "bash"), req: true),
                p("WorkingDirectory", "Working directory (optional)", .folderPath, default: "")
            ],
            outputs: [out("StandardOutput", "ScriptOutput", .text), out("StandardError", "ScriptError", .text), out("ExitCode", "ExitCode", .number)]),
        act("scripting.applescript", "Run AppleScript", "Scripting.RunAppleScript", .scripting, "Execute native macOS AppleScript via osascript",
            params: [p("Script", "AppleScript", .code(language: "applescript"), req: true)],
            outputs: [out("Output", "AppleScriptOutput", .text), out("Error", "AppleScriptError", .text)]),
        act("scripting.javascript", "Run JavaScript", "Scripting.RunJavaScript", .scripting, "Execute JavaScript via JavaScriptCore or macOS JXA (osascript -l JavaScript)",
            params: [
                p("Runtime", "Runtime", .dropdown([DropdownOption("JavaScriptCore"), DropdownOption("JXA (osascript)")]), default: "JavaScriptCore"),
                p("Script", "JavaScript code", .code(language: "javascript"), req: true)
            ],
            outputs: [out("Output", "JSOutput", .text), out("Error", "JSError", .text)]),
        act("scripting.python", "Run Python script", "Scripting.RunPythonScript", .scripting, "Execute Python 3 script and capture output",
            params: [
                p("PythonPath", "Python executable", .expression, default: "python3"),
                p("Script", "Python script", .code(language: "python"), req: true)
            ],
            outputs: [out("Output", "PythonOutput", .text), out("Error", "PythonError", .text), out("ExitCode", "ExitCode", .number)]),

        // MARK: File
        act("file.copy", "Copy file(s)", "File.Copy", .file, "Copy a file to a destination folder or file path",
            params: [
                p("SourcePath", "File(s) to copy", .filePath, req: true),
                p("DestinationPath", "Destination folder or file", .folderPath, req: true),
                p("IfExists", "If file exists", .dropdown([DropdownOption("Overwrite"), DropdownOption("Do nothing"), DropdownOption("Error")]), default: "Overwrite")
            ],
            outputs: [out("CopiedFiles", "CopiedFiles", .list)]),
        act("file.move", "Move file(s)", "File.Move", .file, "Move a file to a destination folder or path",
            params: [
                p("SourcePath", "File to move", .filePath, req: true),
                p("DestinationPath", "Destination folder or path", .folderPath, req: true),
                p("IfExists", "If file exists", .dropdown([DropdownOption("Overwrite"), DropdownOption("Do nothing")]), default: "Overwrite")
            ],
            outputs: [out("MovedFiles", "MovedFiles", .list)]),
        act("file.delete", "Delete file(s)", "File.Delete", .file, "Delete file(s) permanently or move to Trash",
            params: [
                p("FilePath", "File(s) to delete", .filePath, req: true),
                p("MoveToTrash", "Move to Trash instead of permanent delete", .boolean, default: "True")
            ]),
        act("file.rename", "Rename file(s)", "File.RenameFiles", .file, "Rename a file in place",
            params: [
                p("FilePath", "File to rename", .filePath, req: true),
                p("NewName", "New file name (with extension)", .expression, req: true),
                p("IfExists", "If file exists", .dropdown([DropdownOption("Overwrite"), DropdownOption("Do nothing")]), default: "Do nothing")
            ],
            outputs: [out("RenamedFile", "RenamedFile", .file)]),
        act("file.read_text", "Read text from file", "File.ReadTextFromFile", .file, "Read UTF-8 text content or lines list from a file",
            params: [
                p("FilePath", "File path", .filePath, req: true),
                p("StoreContentAs", "Store content as", .dropdown([DropdownOption("Single text value"), DropdownOption("List (each line is a list item)")]), default: "Single text value")
            ],
            outputs: [out("FileContents", "FileContents", .any)]),
        act("file.write_text", "Write text to file", "File.WriteText", .file, "Write or append text to a file",
            params: [
                p("FilePath", "File path", .saveFilePath, req: true),
                p("TextToWrite", "Text to write", .multilineExpression, req: true),
                p("AppendNewLine", "Append new line", .boolean, default: "True"),
                p("IfFileExists", "If file exists", .dropdown([DropdownOption("Overwrite existing content"), DropdownOption("Append content")]), default: "Overwrite existing content")
            ]),
        act("file.read_csv", "Read from CSV file", "File.ReadFromCSVFile", .file, "Parse a CSV or TSV file into a DataTable",
            params: [
                p("FilePath", "File path", .filePath, req: true),
                p("Delimiter", "Delimiter", .dropdown([DropdownOption(","), DropdownOption(";"), DropdownOption("Tab"), DropdownOption("|")]), default: ","),
                p("FirstLineContainsColumnNames", "First line contains column names", .boolean, default: "True"),
                p("TrimFields", "Trim fields", .boolean, default: "True")
            ],
            outputs: [out("CSVTable", "CSVTable", .dataTable)]),
        act("file.write_csv", "Write to CSV file", "File.WriteToCSVFile", .file, "Export a DataTable, List, or Custom Object to a CSV file",
            params: [
                p("VariableToWrite", "Variable to write", .expression, default: "%DataTable%", req: true),
                p("FilePath", "File path", .saveFilePath, req: true),
                p("Delimiter", "Delimiter", .dropdown([DropdownOption(","), DropdownOption(";"), DropdownOption("Tab")]), default: ","),
                p("IncludeHeaders", "Include column headers", .boolean, default: "True"),
                p("IfFileExists", "If file exists", .dropdown([DropdownOption("Overwrite"), DropdownOption("Append")]), default: "Overwrite")
            ]),
        act("file.get_path_part", "Get file path part", "File.GetPathPart", .file, "Split a file path into root, directory, filename, extension, and name without extension",
            params: [p("FilePath", "File path", .filePath, req: true)],
            outputs: [
                out("Directory", "Directory", .text),
                out("FileName", "FileName", .text),
                out("FileNameNoExtension", "FileNameNoExtension", .text),
                out("FileExtension", "FileExtension", .text)
            ]),
        act("file.get_temp_file", "Get temporary file", "File.GetTempFile", .file, "Create a unique temporary file on disk",
            outputs: [out("TempFile", "TempFile", .file)]),
        act("file.wait_for_file", "Wait for file", "File.WaitForFile", .file, "Wait until a file appears or is deleted",
            params: [
                p("FilePath", "File path", .filePath, req: true),
                p("Condition", "Wait for file to be", .dropdown([DropdownOption("Created"), DropdownOption("Deleted")]), default: "Created"),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "30")
            ]),
        act("file.to_base64", "Convert file to Base64", "File.ConvertToBase64", .file, "Encode a file's binary bytes to a Base64 string",
            params: [p("FilePath", "File path", .filePath, req: true)],
            outputs: [out("Base64Text", "Base64Text", .text)]),
        act("file.from_base64", "Convert Base64 to file", "File.ConvertFromBase64", .file, "Decode a Base64 string and write it to a file",
            params: [
                p("Base64Text", "Base64 text", .multilineExpression, req: true),
                p("FilePath", "Destination file path", .saveFilePath, req: true)
            ]),

        // MARK: Folder
        act("folder.get_special", "Get special folder", "Folder.GetSpecialFolder", .folder, "Resolve standard macOS Desktop, Documents, Downloads, Home, or Temp directory",
            params: [
                p("SpecialFolder", "Special folder name", .dropdown([DropdownOption("Desktop"), DropdownOption("Documents"), DropdownOption("Downloads"), DropdownOption("Home"), DropdownOption("Temporary"), DropdownOption("Applications")]), default: "Desktop")
            ],
            outputs: [out("SpecialFolderPath", "SpecialFolderPath", .folder)]),
        act("folder.create", "Create folder", "Folder.Create", .folder, "Create a new folder (including intermediate parent folders)",
            params: [
                p("ParentFolder", "Create new folder into", .folderPath, req: true),
                p("FolderName", "New folder name", .expression, req: true)
            ],
            outputs: [out("NewFolder", "NewFolder", .folder)]),
        act("folder.delete", "Delete folder", "Folder.Delete", .folder, "Delete a folder or move it to Trash",
            params: [
                p("FolderPath", "Folder to delete", .folderPath, req: true),
                p("MoveToTrash", "Move to Trash", .boolean, default: "True")
            ]),
        act("folder.empty", "Empty folder", "Folder.Empty", .folder, "Remove all files and subfolders inside a folder while keeping the folder",
            params: [p("FolderPath", "Folder to empty", .folderPath, req: true)]),
        act("folder.copy", "Copy folder", "Folder.Copy", .folder, "Recursively copy a folder into a destination folder",
            params: [
                p("SourceFolder", "Folder to copy", .folderPath, req: true),
                p("DestinationFolder", "Destination folder", .folderPath, req: true),
                p("Overwrite", "Overwrite existing", .boolean, default: "True")
            ],
            outputs: [out("CopiedFolder", "CopiedFolder", .folder)]),
        act("folder.move", "Move folder", "Folder.Move", .folder, "Move a folder into a destination folder",
            params: [
                p("SourceFolder", "Folder to move", .folderPath, req: true),
                p("DestinationFolder", "Destination folder", .folderPath, req: true)
            ],
            outputs: [out("MovedFolder", "MovedFolder", .folder)]),
        act("folder.rename", "Rename folder", "Folder.Rename", .folder, "Rename an existing folder",
            params: [
                p("FolderPath", "Folder to rename", .folderPath, req: true),
                p("NewName", "New folder name", .expression, req: true)
            ],
            outputs: [out("RenamedFolder", "RenamedFolder", .folder)]),
        act("folder.get_files", "Get files in folder", "Folder.GetFiles", .folder, "List files matching a filter in a folder",
            params: [
                p("FolderPath", "Folder", .folderPath, req: true),
                p("FileFilter", "File filter (e.g. *, *.pdf, *.csv)", .expression, default: "*"),
                p("IncludeSubfolders", "Include subfolders", .boolean, default: "False")
            ],
            outputs: [out("Files", "Files", .list)]),
        act("folder.get_subfolders", "Get subfolders in folder", "Folder.GetSubfolders", .folder, "List immediate or nested subdirectories in a folder",
            params: [
                p("FolderPath", "Folder", .folderPath, req: true),
                p("IncludeSubfolders", "Include subfolders", .boolean, default: "False")
            ],
            outputs: [out("Folders", "Folders", .list)]),

        // MARK: Compression
        act("compression.zip", "ZIP files", "Compression.ZipFiles", .compression, "Create a .zip archive from files or folders",
            params: [
                p("ArchivePath", "Archive path (.zip)", .saveFilePath, req: true),
                p("SourcePaths", "Files or folders to zip (comma or newline separated)", .multilineExpression, req: true)
            ],
            outputs: [out("ZipFile", "ZipFile", .file)]),
        act("compression.unzip", "Unzip files", "Compression.UnzipFiles", .compression, "Extract a .zip archive into a destination folder",
            params: [
                p("ArchivePath", "Archive path (.zip)", .filePath, req: true),
                p("DestinationFolder", "Destination folder", .folderPath, req: true)
            ]),

        // MARK: UI Automation
        act("ui.get_window", "Get window", "UIAutomation.GetWindow", .uiAutomation, "Locate a macOS window by title or active frontmost window",
            params: [
                p("FindMode", "Get window", .dropdown([DropdownOption("Foreground window"), DropdownOption("By title/app name")]), default: "Foreground window"),
                p("WindowTitle", "Window or app title", .expression, default: "", when: ParameterCondition("FindMode", in: ["By title/app name"]))
            ],
            outputs: [out("WindowInfo", "WindowInfo", .customObject)]),
        act("ui.focus_window", "Focus window", "UIAutomation.FocusWindow", .uiAutomation, "Bring an application and window to the foreground",
            params: [p("WindowTitle", "App name or window title", .expression, req: true)]),
        act("ui.set_window_state", "Set window state", "UIAutomation.SetWindowState", .uiAutomation, "Minimize, Maximize/Zoom, Restore, or Close a window",
            params: [
                p("WindowTitle", "App name or window title", .expression, req: true),
                p("State", "Window state", .dropdown([DropdownOption("Minimized"), DropdownOption("Maximized"), DropdownOption("Normal"), DropdownOption("Close")]), default: "Maximized")
            ]),
        act("ui.move_window", "Move window", "UIAutomation.MoveWindow", .uiAutomation, "Move a window to specific screen X, Y coordinates",
            params: [
                p("WindowTitle", "App name or window title", .expression, req: true),
                p("X", "X coordinate", .expression, default: "100"),
                p("Y", "Y coordinate", .expression, default: "100")
            ]),
        act("ui.resize_window", "Resize window", "UIAutomation.ResizeWindow", .uiAutomation, "Resize a window to target width and height",
            params: [
                p("WindowTitle", "App name or window title", .expression, req: true),
                p("Width", "Width", .expression, default: "1024"),
                p("Height", "Height", .expression, default: "768")
            ]),
        act("ui.wait_for_window", "Wait for window", "UIAutomation.WaitForWindow", .uiAutomation, "Wait for a window with matching title to open or close",
            params: [
                p("WindowTitle", "App name or window title", .expression, req: true),
                p("Event", "Wait for window to", .dropdown([DropdownOption("Open"), DropdownOption("Close")]), default: "Open"),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "30")
            ]),
        act("ui.click_element", "Click UI element in window", "UIAutomation.Click", .uiAutomation, "Click a captured macOS Accessibility UI element via AXUIElement / CGEvent",
            params: [
                p("UIElementId", "UI element", .uiElement, req: true),
                p("ClickType", "Click type", .dropdown([DropdownOption("Left click"), DropdownOption("Double click"), DropdownOption("Right click")]), default: "Left click")
            ]),
        act("ui.hover_element", "Hover mouse over UI element in window", "UIAutomation.HoverMouseOverUIElement", .uiAutomation, "Move the cursor over a captured macOS Accessibility UI element",
            params: [
                p("UIElementId", "UI element", .uiElement, req: true)
            ]),
        act("ui.select_dropdown", "Set drop-down list value in window", "UIAutomation.SetDropDownListValue", .uiAutomation, "Open a native pop-up button or combo box and select an option by title",
            params: [
                p("UIElementId", "Drop-down UI element", .uiElement, req: true),
                p("Option", "Option title", .expression, req: true)
            ]),
        act("ui.select_tab", "Select tab in window", "UIAutomation.SelectTab", .uiAutomation, "Activate a named tab inside an application window",
            params: [
                p("WindowTitle", "App name or window title", .expression, req: true),
                p("TabTitle", "Tab title", .expression, req: true)
            ]),
        act("ui.populate_text", "Populate text field in window", "UIAutomation.PopulateTextField", .uiAutomation, "Set or type text into a captured macOS Accessibility text field",
            params: [
                p("UIElementId", "Text field UI element", .uiElement, req: true),
                p("Text", "Text to fill-in", .multilineExpression, req: true),
                p("Mode", "Populate mode", .dropdown([DropdownOption("Replace text"), DropdownOption("Append text")]), default: "Replace text")
            ]),
        act("ui.select_menu", "Select menu option in window", "UIAutomation.SelectMenuOption", .uiAutomation, "Trigger a macOS menu bar item path (e.g. File > Save)",
            params: [
                p("AppName", "Application name", .expression, req: true),
                p("MenuPath", "Menu path (separated by >)", .expression, req: true, placeholder: "File > New")
            ]),
        act("ui.set_checkbox", "Set checkbox state in window", "UIAutomation.SetCheckboxState", .uiAutomation, "Check or uncheck a captured Accessibility checkbox/toggle",
            params: [
                p("UIElementId", "Checkbox UI element", .uiElement, req: true),
                p("State", "Checkbox state", .dropdown([DropdownOption("Checked"), DropdownOption("Unchecked")]), default: "Checked")
            ]),
        act("ui.get_element_details", "Get details of UI element in window", "UIAutomation.GetDetailsOfUIElement", .uiAutomation, "Read AXValue, AXTitle, AXRole, or position of a captured UI element",
            params: [
                p("UIElementId", "UI element", .uiElement, req: true),
                p("AttributeName", "Attribute", .dropdown([DropdownOption("AXValue"), DropdownOption("AXTitle"), DropdownOption("AXRole"), DropdownOption("AXEnabled"), DropdownOption("Frame")]), default: "AXValue")
            ],
            outputs: [out("AttributeValue", "AttributeValue", .text)]),
        act("ui.extract_data", "Extract data from window", "UIAutomation.ExtractData", .uiAutomation, "Scrape child text/table rows from a macOS Accessibility window or element",
            params: [
                p("WindowTitle", "App name or window title", .expression, req: true),
                p("MaxRows", "Max elements", .number, default: "100")
            ],
            outputs: [out("DataFromWindow", "DataFromWindow", .dataTable)]),
        act("ui.screenshot_element", "Take screenshot of UI element", "UIAutomation.TakeScreenshotOfUIElement", .uiAutomation, "Capture a PNG screenshot of a captured UI element's bounding box",
            params: [
                p("UIElementId", "UI element", .uiElement, req: true),
                p("SaveToFile", "Save to file path (optional)", .saveFilePath, default: "")
            ],
            outputs: [out("ElementImage", "ElementScreenshot", .image)]),

        // MARK: Mouse and Keyboard
        act("mouse.get_position", "Get mouse position", "MouseAndKeyboard.GetMousePosition", .mouseAndKeyboard, "Read the current global cursor X and Y coordinates",
            outputs: [out("MousePositionX", "MousePositionX", .number), out("MousePositionY", "MousePositionY", .number)]),
        act("mouse.move", "Move mouse", "MouseAndKeyboard.MoveMouse", .mouseAndKeyboard, "Move the cursor smoothly or immediately to screen coordinates",
            params: [
                p("X", "X", .expression, default: "0", req: true),
                p("Y", "Y", .expression, default: "0", req: true),
                p("MovementStyle", "Movement style", .dropdown([DropdownOption("Instant"), DropdownOption("Smooth")]), default: "Smooth")
            ]),
        act("mouse.move_to_image", "Move mouse to image", "MouseAndKeyboard.MoveMouseToImage", .mouseAndKeyboard, "Find a captured template image on screen and move/click cursor",
            params: [
                p("ImageId", "Template image", .imageAsset, req: true),
                p("Tolerance", "Match threshold (0.5 - 1.0)", .expression, default: "0.85"),
                p("SendClick", "Click after moving", .dropdown([DropdownOption("Move only"), DropdownOption("Left click"), DropdownOption("Double click")]), default: "Left click")
            ],
            outputs: [out("FoundX", "FoundX", .number), out("FoundY", "FoundY", .number)]),
        act("mouse.wait_for_image", "Wait for image on screen", "MouseAndKeyboard.WaitForImage", .mouseAndKeyboard, "Poll the screen until a captured template image appears or disappears",
            params: [
                p("ImageId", "Template image", .imageAsset, req: true),
                p("Event", "Wait for image to", .dropdown([DropdownOption("Appear"), DropdownOption("Disappear")]), default: "Appear"),
                p("Tolerance", "Match threshold (0.5 - 1.0)", .expression, default: "0.85"),
                p("TimeoutSeconds", "Timeout (seconds)", .number, default: "20")
            ],
            outputs: [out("FoundX", "FoundImageX", .number), out("FoundY", "FoundImageY", .number)]),
        act("mouse.move_to_text", "Move mouse to text on screen", "MouseAndKeyboard.MoveMouseToTextOnScreen", .mouseAndKeyboard, "Locate text on screen with Vision OCR and move/click cursor on it",
            params: [
                p("TextToFind", "Text to find", .expression, req: true),
                p("SendClick", "Click after moving", .dropdown([DropdownOption("Move only"), DropdownOption("Left click"), DropdownOption("Double click")]), default: "Left click")
            ],
            outputs: [out("FoundX", "FoundX", .number), out("FoundY", "FoundY", .number)]),
        act("mouse.click", "Send mouse click", "MouseAndKeyboard.SendMouseClick", .mouseAndKeyboard, "Send a mouse click at specific X/Y coordinates or current cursor position",
            params: [
                p("ClickType", "Mouse event to send", .dropdown([DropdownOption("Left click"), DropdownOption("Right click"), DropdownOption("Double click"), DropdownOption("Middle click"), DropdownOption("Left button down"), DropdownOption("Left button up")]), default: "Left click"),
                p("ClickLocation", "Click location", .dropdown([DropdownOption("At specific coordinates (X, Y)"), DropdownOption("At current mouse position")]), default: "At specific coordinates (X, Y)"),
                p("X", "X", .expression, default: "0", req: true, when: ParameterCondition("ClickLocation", in: ["At specific coordinates (X, Y)"])),
                p("Y", "Y", .expression, default: "0", req: true, when: ParameterCondition("ClickLocation", in: ["At specific coordinates (X, Y)"]))
            ]),
        act("mouse.drag", "Drag and drop mouse", "MouseAndKeyboard.DragMouse", .mouseAndKeyboard, "Press mouse button at start coordinates, drag smoothly, and release at destination",
            params: [
                p("FromX", "Start X", .expression, default: "0", req: true),
                p("FromY", "Start Y", .expression, default: "0", req: true),
                p("ToX", "End X", .expression, default: "200", req: true),
                p("ToY", "End Y", .expression, default: "200", req: true),
                p("Button", "Mouse button", .dropdown([DropdownOption("Left button"), DropdownOption("Right button")]), default: "Left button"),
                p("DurationMs", "Drag duration (ms)", .number, default: "300")
            ]),
        act("mouse.scroll", "Scroll mouse wheel", "MouseAndKeyboard.Scroll", .mouseAndKeyboard, "Scroll vertically or horizontally via CGEvent",
            params: [
                p("Direction", "Direction", .dropdown([DropdownOption("Down"), DropdownOption("Up"), DropdownOption("Left"), DropdownOption("Right")]), default: "Down"),
                p("Amount", "Scroll lines", .expression, default: "5")
            ]),
        act("keyboard.send_keys", "Send keys", "MouseAndKeyboard.SendKeys", .mouseAndKeyboard, "Type text and special keys like {Command}c, {Return}, {Tab}, {Shift}{Tab}, {Escape}",
            params: [
                p("TextToSend", "Text & keystrokes to send", .sendKeys, req: true, placeholder: "Hello{Return} or {Command}a"),
                p("DelayBetweenKeysMs", "Delay between keystrokes (ms)", .number, default: "15")
            ]),
        act("keyboard.send_shortcut", "Send keyboard shortcut", "MouseAndKeyboard.SendShortcut", .mouseAndKeyboard, "Press a keyboard shortcut combination (e.g. Command+C, Command+Shift+4)",
            params: [
                p("Shortcut", "Keyboard shortcut", .keyShortcut, default: "Command+C", req: true),
                p("RepeatCount", "Repeat count", .number, default: "1")
            ]),
        act("keyboard.press_release", "Press/release key", "MouseAndKeyboard.PressOrReleaseKey", .mouseAndKeyboard, "Press and hold or release any modifier, function, navigation, or character key",
            params: [
                p("Key", "Key name (e.g. Command, Shift, Return, Tab, Escape, Space, F5, A)", .expression, default: "Shift", req: true),
                p("State", "Action", .dropdown([DropdownOption("Press"), DropdownOption("Release")]), default: "Press")
            ]),
        act("keyboard.wait_for_shortcut", "Wait for shortcut key", "MouseAndKeyboard.WaitForShortcutKey", .mouseAndKeyboard, "Pause execution until the user presses a key shortcut",
            params: [
                p("Shortcut", "Shortcut (e.g. Command+Shift+Space)", .keyShortcut, default: "Command+Shift+Space", req: true),
                p("TimeoutSeconds", "Timeout (seconds, 0 = forever)", .number, default: "30")
            ])
    ]
}
