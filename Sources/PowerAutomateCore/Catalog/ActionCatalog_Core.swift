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
    static let coreFlowActions: [ActionDefinition] = [
        // MARK: Variables
        act("variables.set", "Set variable", "SET", .variables, "Assign a value or expression to a variable",
            params: [
                p("Value", "To", .multilineExpression, default: "", req: true, placeholder: "Text, number, or %Expression%")
            ],
            outputs: [out("Variable", "NewVar", .any, "Target variable")],
            onError: false, keys: ["assign", "var", "let"]),
        act("variables.increase", "Increase variable", "Variables.IncreaseVariable", .variables, "Increment a numeric variable",
            params: [
                p("VariableName", "Variable name", .variableName, default: "Counter", req: true),
                p("Value", "Increase value", .expression, default: "1", req: true)
            ]),
        act("variables.decrease", "Decrease variable", "Variables.DecreaseVariable", .variables, "Decrement a numeric variable",
            params: [
                p("VariableName", "Variable name", .variableName, default: "Counter", req: true),
                p("Value", "Decrease value", .expression, default: "1", req: true)
            ]),
        act("variables.truncate_number", "Truncate number", "Variables.TruncateNumber", .variables, "Get integer part, decimal part, or round a number",
            params: [
                p("Number", "Number to truncate", .expression, req: true),
                p("Operation", "Operation", .dropdown([DropdownOption("Get integer part"), DropdownOption("Get decimal part"), DropdownOption("Round number")]), default: "Round number"),
                p("DecimalPlaces", "Decimal places", .number, default: "0", when: ParameterCondition("Operation", in: ["Round number"]))
            ],
            outputs: [out("TruncatedValue", "TruncatedValue", .number)]),
        act("variables.random_number", "Generate random number", "Variables.GenerateRandomNumber", .variables, "Generate a random integer or decimal within a range",
            params: [
                p("MinValue", "Minimum value", .expression, default: "1", req: true),
                p("MaxValue", "Maximum value", .expression, default: "100", req: true),
                p("GenerateMultiple", "Generate multiple numbers", .boolean, default: "False"),
                p("Count", "Count", .number, default: "5", when: ParameterCondition("GenerateMultiple", in: ["True"]))
            ],
            outputs: [out("RandomNumber", "RandomNumber", .any)]),
        act("variables.create_list", "Create new list", "Variables.CreateNewList", .variables, "Initialize a new empty or populated list",
            params: [
                p("InitialItems", "Initial items (comma or newline separated)", .multilineExpression, default: "")
            ],
            outputs: [out("List", "List", .list)]),
        act("variables.add_to_list", "Add item to list", "Variables.AddItemToList", .variables, "Append an item into a list variable",
            params: [
                p("Item", "Add item", .expression, req: true),
                p("List", "Into list", .expression, default: "%List%", req: true)
            ]),
        act("variables.remove_from_list", "Remove item from list", "Variables.RemoveItemFromList", .variables, "Remove item by index or value from a list",
            params: [
                p("RemoveBy", "Remove item by", .dropdown([DropdownOption("Index"), DropdownOption("Value")]), default: "Index"),
                p("Index", "At index (0-based)", .expression, default: "0", when: ParameterCondition("RemoveBy", in: ["Index"])),
                p("Value", "With value", .expression, when: ParameterCondition("RemoveBy", in: ["Value"])),
                p("List", "From list", .expression, default: "%List%", req: true)
            ]),
        act("variables.clear_list", "Clear list", "Variables.ClearList", .variables, "Remove all items from a list",
            params: [p("List", "List", .expression, default: "%List%", req: true)]),
        act("variables.sort_list", "Sort list", "Variables.SortList", .variables, "Sort items in a list ascending or descending",
            params: [
                p("List", "List", .expression, default: "%List%", req: true),
                p("SortOrder", "Order", .dropdown([DropdownOption("Ascending"), DropdownOption("Descending")]), default: "Ascending")
            ]),
        act("variables.shuffle_list", "Shuffle list", "Variables.ShuffleList", .variables, "Randomly shuffle items in a list",
            params: [p("List", "List", .expression, default: "%List%", req: true)]),
        act("variables.merge_lists", "Merge lists", "Variables.MergeLists", .variables, "Combine two lists into a new list",
            params: [
                p("FirstList", "First list", .expression, default: "%List1%", req: true),
                p("SecondList", "Second list", .expression, default: "%List2%", req: true)
            ],
            outputs: [out("MergedList", "OutputList", .list)]),
        act("variables.reverse_list", "Reverse list", "Variables.ReverseList", .variables, "Reverse the order of items in a list",
            params: [p("List", "List", .expression, default: "%List%", req: true)]),
        act("variables.remove_duplicates", "Remove duplicate items from list", "Variables.RemoveDuplicateItemsFromList", .variables, "Remove duplicate values from a list",
            params: [
                p("List", "List", .expression, default: "%List%", req: true),
                p("IgnoreCase", "Ignore text case", .boolean, default: "False")
            ]),
        act("variables.subtract_lists", "Subtract lists", "Variables.SubtractLists", .variables, "Return items from the first list that are not present in the second list",
            params: [
                p("FirstList", "First list", .expression, default: "%List1%", req: true),
                p("SecondList", "Second list", .expression, default: "%List2%", req: true),
                p("IgnoreCase", "Ignore text case", .boolean, default: "False")
            ],
            outputs: [out("ListDifference", "ListDifference", .list)]),
        act("variables.find_common_items", "Find common list items", "Variables.FindCommonListItems", .variables, "Return items present in both lists",
            params: [
                p("FirstList", "First list", .expression, default: "%List1%", req: true),
                p("SecondList", "Second list", .expression, default: "%List2%", req: true),
                p("IgnoreCase", "Ignore text case", .boolean, default: "False")
            ],
            outputs: [out("CommonItems", "ListIntersection", .list)]),
        act("variables.filter_list", "Filter list", "Variables.FilterList", .variables, "Filter items in a list matching a condition",
            params: [
                p("List", "List", .expression, default: "%List%", req: true),
                p("Operator", "Operator", .dropdown(comparisonOperators), default: "Contains"),
                p("Value", "Value", .expression, default: "", when: ParameterCondition("Operator", in: binaryComparisonOperatorValues))
            ],
            outputs: [out("FilteredList", "FilteredList", .list)]),
        act("variables.set_list_item", "Set list item", "Variables.SetListItem", .variables, "Replace an item at a 0-based index in a list",
            params: [
                p("List", "List", .expression, default: "%List%", req: true),
                p("Index", "Index (0-based)", .expression, default: "0", req: true),
                p("Value", "Value", .expression, req: true)
            ]),
        act("variables.create_datatable", "Create new data table", "Variables.CreateNewDataTable", .variables, "Create a structured table with named columns and rows",
            params: [
                p("Columns", "Columns (comma separated)", .expression, default: "Column1,Column2"),
                p("RowsJSON", "Initial rows (JSON array of arrays, optional)", .multilineExpression, default: "[]")
            ],
            outputs: [out("DataTable", "DataTable", .dataTable)]),
        act("variables.insert_row", "Insert row into data table", "Variables.InsertRowIntoDataTable", .variables, "Append or insert a row into a DataTable",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Location", "Insert location", .dropdown([DropdownOption("End of data table"), DropdownOption("Before row index")]), default: "End of data table"),
                p("RowIndex", "Row index (0-based)", .expression, default: "0", when: ParameterCondition("Location", in: ["Before row index"])),
                p("RowValues", "New row values (comma separated or %List%)", .expression, req: true)
            ]),
        act("variables.update_datatable", "Update data table item", "Variables.ModifyDataTableItem", .variables, "Update a specific cell in a DataTable",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Column", "Column name or 0-based index", .expression, default: "0", req: true),
                p("Row", "Row index (0-based)", .expression, default: "0", req: true),
                p("Value", "Value", .expression, req: true)
            ]),
        act("variables.delete_row", "Delete row from data table", "Variables.DeleteRowFromDataTable", .variables, "Delete a row from a DataTable by index",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Row", "Row index (0-based)", .expression, default: "0", req: true)
            ]),
        act("variables.insert_column", "Insert column into data table", "Variables.InsertColumnIntoDataTable", .variables, "Add a new column to a DataTable with an optional default value",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("ColumnName", "Column name", .expression, default: "NewColumn", req: true),
                p("Location", "Insert location", .dropdown([DropdownOption("End of data table"), DropdownOption("Before column index")]), default: "End of data table"),
                p("ColumnIndex", "Column index (0-based)", .expression, default: "0", when: ParameterCondition("Location", in: ["Before column index"])),
                p("DefaultValue", "Default value for existing rows", .expression, default: "")
            ]),
        act("variables.delete_column", "Delete column from data table", "Variables.DeleteColumnFromDataTable", .variables, "Remove a column from a DataTable by name or 0-based index",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Column", "Column name or 0-based index", .expression, default: "0", req: true)
            ]),
        act("variables.filter_datatable", "Filter data table", "Variables.FilterDataTable", .variables, "Return a new DataTable containing rows matching a column condition",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Column", "Column name or 0-based index", .expression, default: "0", req: true),
                p("Operator", "Operator", .dropdown(comparisonOperators), default: "Equal to (=)"),
                p("Value", "Value", .expression, default: "", when: ParameterCondition("Operator", in: binaryComparisonOperatorValues))
            ],
            outputs: [out("FilteredTable", "FilteredDataTable", .dataTable)]),
        act("variables.sort_datatable", "Sort data table", "Variables.SortDataTable", .variables, "Sort rows in a DataTable by a column ascending or descending",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Column", "Column name or 0-based index", .expression, default: "0", req: true),
                p("SortOrder", "Order", .dropdown([DropdownOption("Ascending"), DropdownOption("Descending")]), default: "Ascending")
            ]),
        act("variables.delete_duplicate_rows", "Delete duplicate rows from data table", "Variables.DeleteDuplicateRowsFromDataTable", .variables, "Remove duplicate rows from a DataTable",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("IgnoreCase", "Ignore text case", .boolean, default: "False")
            ]),
        act("variables.delete_empty_rows", "Delete empty rows from data table", "Variables.DeleteEmptyRowsFromDataTable", .variables, "Remove rows where every cell is empty or whitespace",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true)
            ]),
        act("variables.retrieve_column", "Retrieve data table column into list", "Variables.RetrieveDataTableColumnIntoList", .variables, "Extract all cell values from a single DataTable column into a List",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Column", "Column name or 0-based index", .expression, default: "0", req: true)
            ],
            outputs: [out("ColumnValues", "ColumnAsList", .list)]),
        act("variables.merge_datatables", "Merge data tables", "Variables.MergeDataTables", .variables, "Combine two DataTables by appending rows or joining columns side by side",
            params: [
                p("FirstTable", "First data table", .expression, default: "%DataTable1%", req: true),
                p("SecondTable", "Second data table", .expression, default: "%DataTable2%", req: true),
                p("Mode", "Merge mode", .dropdown([DropdownOption("Append rows"), DropdownOption("Join side by side")]), default: "Append rows")
            ],
            outputs: [out("MergedTable", "MergedDataTable", .dataTable)]),
        act("variables.find_replace_datatable", "Find or replace in data table", "Variables.FindOrReplaceInDataTable", .variables, "Search cells in a DataTable and optionally replace matches",
            params: [
                p("DataTable", "Data table", .expression, default: "%DataTable%", req: true),
                p("Mode", "Search mode", .dropdown([DropdownOption("Find"), DropdownOption("Find and replace")]), default: "Find"),
                p("TextToFind", "Text to find", .expression, req: true),
                p("ReplaceWith", "Replace with", .expression, when: ParameterCondition("Mode", in: ["Find and replace"])),
                p("UseRegex", "Use regular expressions", .boolean, default: "False")
            ],
            outputs: [out("Matches", "DataTableMatches", .dataTable)]),
        act("variables.json_to_object", "Convert JSON to custom object", "Variables.ConvertJsonToCustomObject", .variables, "Parse a JSON string into a Custom Object or List",
            params: [p("JSON", "JSON", .multilineExpression, req: true)],
            outputs: [out("CustomObject", "JsonAsCustomObject", .customObject)]),
        act("variables.object_to_json", "Convert custom object to JSON", "Variables.ConvertCustomObjectToJson", .variables, "Serialize a Custom Object, List, or DataTable to JSON",
            params: [
                p("CustomObject", "Custom object", .expression, default: "%CustomObject%", req: true),
                p("PrettyPrint", "Pretty print", .boolean, default: "True")
            ],
            outputs: [out("JSON", "CustomObjectAsJson", .text)]),
        act("variables.set_property", "Set property in custom object", "Variables.SetProperty", .variables, "Create or update a key/value property on a Custom Object variable",
            params: [
                p("CustomObject", "Custom object variable", .expression, default: "%CustomObject%", req: true),
                p("PropertyName", "Property name", .expression, req: true),
                p("Value", "Value", .expression, req: true)
            ]),
        act("variables.create_object", "Create custom object", "Variables.CreateCustomObject", .variables, "Initialize a new empty or JSON-populated Custom Object",
            params: [
                p("InitialJSON", "Initial JSON object (optional)", .multilineExpression, default: "{}")
            ],
            outputs: [out("CustomObject", "CustomObject", .customObject)]),
        act("variables.remove_property", "Remove property from custom object", "Variables.RemoveProperty", .variables, "Delete a property key from a Custom Object variable",
            params: [
                p("CustomObject", "Custom object variable", .expression, default: "%CustomObject%", req: true),
                p("PropertyName", "Property name", .expression, req: true)
            ]),
        act("variables.merge_objects", "Merge custom objects", "Variables.MergeCustomObjects", .variables, "Merge properties from two Custom Objects into a new Custom Object",
            params: [
                p("FirstObject", "First custom object", .expression, default: "%Object1%", req: true),
                p("SecondObject", "Second custom object", .expression, default: "%Object2%", req: true)
            ],
            outputs: [out("MergedObject", "MergedObject", .customObject)]),

        // MARK: Conditionals
        act("conditionals.if", "If", "IF", .conditionals, "Evaluate a condition and execute the block if true",
            params: [
                p("FirstOperand", "First operand", .expression, req: true),
                p("Operator", "Operator", .dropdown(comparisonOperators), default: "Equal to (=)"),
                p("SecondOperand", "Second operand", .expression, default: "", when: ParameterCondition("Operator", in: binaryComparisonOperatorValues))
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.else_if", "Else if", "ELSE IF", .conditionals, "Evaluate an alternative condition inside an If block",
            params: [
                p("FirstOperand", "First operand", .expression, req: true),
                p("Operator", "Operator", .dropdown(comparisonOperators), default: "Equal to (=)"),
                p("SecondOperand", "Second operand", .expression, default: "", when: ParameterCondition("Operator", in: binaryComparisonOperatorValues))
            ],
            role: .blockMid, onError: false),
        act("conditionals.else", "Else", "ELSE", .conditionals, "Fallback branch when prior If / Else if conditions are false",
            role: .blockMid, onError: false),
        act("conditionals.end", "End", "END", .conditionals, "End a conditional block",
            role: .blockEnd, onError: false),
        act("conditionals.switch", "Switch", "SWITCH", .conditionals, "Branch execution based on a value",
            params: [p("ValueToCheck", "Value to check", .expression, req: true)],
            role: .blockStart, endId: "conditionals.end_switch", mids: ["conditionals.case"], onError: false),
        act("conditionals.case", "Case", "CASE", .conditionals, "Define a matching branch inside a Switch block",
            params: [
                p("Operator", "Operator", .dropdown(comparisonOperators), default: "Equal to (=)"),
                p("Value", "Value to compare", .expression, req: true, when: ParameterCondition("Operator", in: binaryComparisonOperatorValues))
            ],
            role: .blockMid, onError: false),
        act("conditionals.default_case", "Default case", "DEFAULT", .conditionals, "Fallback branch inside a Switch block",
            role: .blockMid, onError: false),
        act("conditionals.end_switch", "End switch", "END", .conditionals, "End a Switch block",
            role: .blockEnd, onError: false),
        act("conditionals.if_file_exists", "If file exists", "IF (File.Exists)", .conditionals, "Check whether a file exists or does not exist",
            params: [
                p("Condition", "If file", .dropdown([DropdownOption("Exists"), DropdownOption("Doesn't exist")]), default: "Exists"),
                p("FilePath", "File path", .filePath, req: true)
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_folder_exists", "If folder exists", "IF (Folder.Exists)", .conditionals, "Check whether a folder exists or does not exist",
            params: [
                p("Condition", "If folder", .dropdown([DropdownOption("Exists"), DropdownOption("Doesn't exist")]), default: "Exists"),
                p("FolderPath", "Folder path", .folderPath, req: true)
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_process", "If process", "IF (Process.IfProcess)", .conditionals, "Check whether a macOS process is running or not",
            params: [
                p("Condition", "If process is", .dropdown([DropdownOption("Running"), DropdownOption("Not running")]), default: "Running"),
                p("ProcessName", "Process name", .expression, req: true, placeholder: "Safari")
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_window", "If window", "IF (UIAutomation.IfWindow)", .conditionals, "Check if an application window is open or focused",
            params: [
                p("Condition", "Window is", .dropdown([DropdownOption("Open"), DropdownOption("Not open"), DropdownOption("Focused")]), default: "Open"),
                p("WindowTitle", "Window or app title (contains)", .expression, req: true)
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_ui_element", "If window contains UI element", "IF (UIAutomation.IfElement)", .conditionals, "Check whether a captured Accessibility UI element currently exists",
            params: [
                p("Condition", "If UI element", .dropdown([DropdownOption("Exists"), DropdownOption("Doesn't exist")]), default: "Exists"),
                p("UIElementId", "UI element", .uiElement, req: true)
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_image", "If image", "IF (MouseAndKeyboard.IfImage)", .conditionals, "Check if a captured template image is visible on screen",
            params: [
                p("Condition", "If image", .dropdown([DropdownOption("Exists on screen"), DropdownOption("Does not exist on screen")]), default: "Exists on screen"),
                p("ImageId", "Image", .imageAsset, req: true),
                p("Tolerance", "Tolerance (0.5 - 1.0)", .expression, default: "0.85")
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_text_on_screen", "If text on screen (OCR)", "IF (OCR.IfTextOnScreen)", .conditionals, "Use macOS Vision OCR to check if text appears on screen",
            params: [
                p("Condition", "Condition", .dropdown([DropdownOption("Text exists"), DropdownOption("Text does not exist")]), default: "Text exists"),
                p("TextToFind", "Text to find", .expression, req: true),
                p("CaseSensitive", "Case sensitive", .boolean, default: "False")
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),
        act("conditionals.if_web_page_contains", "If web page contains", "IF (WebAutomation.IfWebPageContains)", .conditionals, "Check whether the active browser page contains text or selector",
            params: [
                p("Browser", "Browser instance", .expression, default: "%Browser%", req: true),
                p("CheckMode", "Check", .dropdown([DropdownOption("Text"), DropdownOption("Element (CSS selector)")]), default: "Text"),
                p("Target", "Text or CSS selector", .expression, req: true),
                p("Negate", "Negate condition", .boolean, default: "False")
            ],
            role: .blockStart, endId: "conditionals.end", onError: false),

        // MARK: Loops
        act("loops.loop", "Loop", "LOOP", .loops, "Iterate a fixed number of times with an index variable",
            params: [
                p("StartIndex", "Start from", .expression, default: "1", req: true),
                p("EndIndex", "End to", .expression, default: "10", req: true),
                p("Increment", "Increment by", .expression, default: "1", req: true)
            ],
            outputs: [out("LoopIndex", "LoopIndex", .number)],
            role: .blockStart, endId: "loops.end", onError: false),
        act("loops.loop_condition", "Loop condition", "LOOP WHILE", .loops, "Repeat while a condition evaluates to true",
            params: [
                p("FirstOperand", "First operand", .expression, req: true),
                p("Operator", "Operator", .dropdown(comparisonOperators), default: "Less than (<)"),
                p("SecondOperand", "Second operand", .expression, default: "10", when: ParameterCondition("Operator", in: binaryComparisonOperatorValues))
            ],
            role: .blockStart, endId: "loops.end", onError: false),
        act("loops.for_each", "For each", "LOOP FOREACH", .loops, "Iterate over every item in a List, DataTable, or Text lines",
            params: [p("ValueToIterate", "Value to iterate", .expression, default: "%List%", req: true)],
            outputs: [out("CurrentItem", "CurrentItem", .any)],
            role: .blockStart, endId: "loops.end", onError: false),
        act("loops.next", "Next loop", "NEXT LOOP", .loops, "Skip the rest of the current iteration and continue to next",
            onError: false),
        act("loops.exit", "Exit loop", "EXIT LOOP", .loops, "Break out of the enclosing loop immediately",
            onError: false),
        act("loops.end", "End", "END", .loops, "End a loop block",
            role: .blockEnd, onError: false),

        // MARK: Flow control
        act("flow.comment", "Comment", "#", .flowControl, "Add a non-executing documentation comment",
            params: [p("Text", "Comment", .multilineExpression, default: "Add note here")],
            onError: false),
        act("flow.log_message", "Log message", "Flow.LogMessage", .flowControl, "Write a structured entry to the flow execution log",
            params: [
                p("Message", "Message", .multilineExpression, req: true),
                p("Severity", "Severity", .dropdown([DropdownOption("Info"), DropdownOption("Warning"), DropdownOption("Error"), DropdownOption("Success")]), default: "Info")
            ],
            onError: false),
        act("flow.label", "Label", "LABEL", .flowControl, "Define a jump target label within the subflow",
            params: [p("Name", "Label name", .expression, req: true)],
            onError: false),
        act("flow.goto", "Go to", "GOTO", .flowControl, "Jump execution to a named Label in the current subflow",
            params: [p("LabelName", "Label", .expression, req: true)],
            onError: false),
        act("flow.run_subflow", "Run subflow", "CALL", .flowControl, "Invoke another subflow in this flow",
            params: [p("SubflowName", "Subflow", .subflow, req: true)],
            onError: false),
        act("flow.exit_subflow", "Exit subflow", "EXIT FUNCTION", .flowControl, "Return immediately from the current subflow",
            onError: false),
        act("flow.wait", "Wait", "WAIT", .flowControl, "Pause flow execution for a duration in seconds",
            params: [p("Duration", "Duration (seconds)", .expression, default: "1", req: true)],
            onError: false),
        act("flow.stop", "Stop flow", "EXIT", .flowControl, "Terminate the entire flow immediately",
            params: [
                p("Result", "End flow", .dropdown([DropdownOption("Successfully"), DropdownOption("With error message")]), default: "Successfully"),
                p("ErrorMessage", "Error message", .expression, default: "Flow stopped by user", when: ParameterCondition("Result", in: ["With error message"]))
            ],
            onError: false),
        act("flow.on_block_error", "On block error", "ON BLOCK ERROR", .flowControl, "Catch any error raised by actions inside this block",
            params: [
                p("Name", "Block name", .expression, default: "ErrorHandler"),
                p("Behavior", "If an error occurs", .dropdown([DropdownOption("Continue flow run"), DropdownOption("Retry block"), DropdownOption("Go to label"), DropdownOption("Throw error")]), default: "Continue flow run"),
                p("RetryCount", "Max retries", .number, default: "1", when: ParameterCondition("Behavior", in: ["Retry block"])),
                p("RetryIntervalSec", "Retry interval (seconds)", .number, default: "1", when: ParameterCondition("Behavior", in: ["Retry block"])),
                p("GoToLabel", "Go to label", .expression, default: "", req: true, when: ParameterCondition("Behavior", in: ["Go to label"])),
                p("SetVariableName", "Set variable on error (optional)", .variableName, default: ""),
                p("SetVariableValue", "Variable value", .expression, default: ""),
                p("RunSubflow", "Run subflow on error (optional)", .subflow, default: "")
            ],
            role: .blockStart, endId: "flow.end_block_error", onError: false),
        act("flow.end_block_error", "End block error", "END", .flowControl, "End an On block error scope",
            role: .blockEnd, onError: false),
        act("flow.get_last_error", "Get last error", "ERROR", .flowControl, "Retrieve the most recent runtime error details",
            outputs: [out("LastError", "LastError", .error)],
            onError: false),
        act("flow.region", "Region", "REGION", .flowControl, "Group actions into a named collapsible organizational region",
            params: [p("Name", "Region name", .expression, default: "Region")],
            role: .blockStart, endId: "flow.end_region", onError: false),
        act("flow.end_region", "End region", "ENDREGION", .flowControl, "End a Region block",
            role: .blockEnd, onError: false),

        // MARK: Run flow
        act("runflow.desktop_flow", "Run desktop flow", "RunDesktopFlow", .runFlow, "Execute another saved desktop flow and collect its output variables",
            params: [
                p("FlowName", "Desktop flow name", .expression, req: true),
                p("InputJSON", "Input variables JSON (optional)", .multilineExpression, default: "{}")
            ],
            outputs: [out("FlowOutputs", "ChildFlowOutputs", .customObject)]),
        act("runflow.apple_shortcut", "Run Apple Shortcut", "MacOS.RunShortcut", .runFlow, "Run a macOS Shortcuts.app shortcut with optional text input",
            params: [
                p("ShortcutName", "Shortcut name", .expression, req: true),
                p("InputText", "Input text (optional)", .multilineExpression, default: "")
            ],
            outputs: [out("ShortcutOutput", "ShortcutOutput", .text)]),

        // MARK: Message boxes
        act("message.display", "Display message", "Display.ShowMessageDialog", .messageBoxes, "Show a native macOS alert dialog with custom buttons",
            params: [
                p("Title", "Message box title", .expression, default: "Mac Automate"),
                p("Message", "Message to display", .multilineExpression, req: true),
                p("Icon", "Message box icon", .dropdown([DropdownOption("Information"), DropdownOption("Warning"), DropdownOption("Error"), DropdownOption("Question")]), default: "Information"),
                p("Buttons", "Message box buttons", .dropdown([DropdownOption("OK"), DropdownOption("OK / Cancel"), DropdownOption("Yes / No"), DropdownOption("Yes / No / Cancel")]), default: "OK")
            ],
            outputs: [out("ButtonPressed", "ButtonPressed", .text)]),
        act("message.input", "Display input dialog", "Display.InputDialog", .messageBoxes, "Prompt the user to enter text or a password",
            params: [
                p("Title", "Input dialog title", .expression, default: "Input Required"),
                p("Message", "Input dialog message", .multilineExpression, req: true),
                p("DefaultValue", "Default value", .expression, default: ""),
                p("InputType", "Input type", .dropdown([DropdownOption("Single line"), DropdownOption("Multiline"), DropdownOption("Password")]), default: "Single line")
            ],
            outputs: [out("UserInput", "UserInput", .text), out("ButtonPressed", "ButtonPressed", .text)]),
        act("message.select_date", "Display select date dialog", "Display.SelectDateTimeDialog", .messageBoxes, "Prompt the user to pick a date/time",
            params: [
                p("Title", "Title", .expression, default: "Select Date"),
                p("Message", "Prompt", .expression, default: "Choose a date:"),
                p("IncludeTime", "Include time", .boolean, default: "False")
            ],
            outputs: [out("SelectedDate", "SelectedDate", .dateTime), out("ButtonPressed", "ButtonPressed", .text)]),
        act("message.select_list", "Display select from list dialog", "Display.SelectFromListDialog", .messageBoxes, "Prompt the user to select from a list of items",
            params: [
                p("Title", "Title", .expression, default: "Select Item"),
                p("Message", "Prompt", .expression, default: "Choose an option:"),
                p("List", "List or comma-separated options", .expression, req: true),
                p("AllowMultiple", "Allow multiple selection", .boolean, default: "False")
            ],
            outputs: [out("SelectedItem", "SelectedItem", .any), out("ButtonPressed", "ButtonPressed", .text)]),
        act("message.select_file", "Display select file dialog", "Display.SelectFile", .messageBoxes, "Open a native macOS file chooser dialog",
            params: [
                p("Title", "Dialog title", .expression, default: "Select File"),
                p("InitialFolder", "Initial folder", .folderPath, default: ""),
                p("AllowedExtensions", "Allowed extensions (comma separated, optional)", .expression, default: ""),
                p("AllowMultiple", "Allow multiple files", .boolean, default: "False")
            ],
            outputs: [out("SelectedFile", "SelectedFile", .any), out("ButtonPressed", "ButtonPressed", .text)]),
        act("message.select_folder", "Display select folder dialog", "Display.SelectFolder", .messageBoxes, "Open a native macOS folder chooser dialog",
            params: [
                p("Description", "Description", .expression, default: "Select Folder"),
                p("InitialFolder", "Initial folder", .folderPath, default: "")
            ],
            outputs: [out("SelectedFolder", "SelectedFolder", .text), out("ButtonPressed", "ButtonPressed", .text)]),
        act("message.notification", "Display notification", "Display.ShowNotification", .messageBoxes, "Deliver a macOS Notification Center banner",
            params: [
                p("Title", "Title", .expression, default: "Mac Automate"),
                p("Subtitle", "Subtitle", .expression, default: ""),
                p("Body", "Message", .multilineExpression, req: true)
            ]),
        act("message.custom_form", "Display custom form", "Display.ShowCustomDialog", .messageBoxes, "Present a multi-field macOS input form defined by a JSON field specification",
            params: [
                p("Title", "Form title", .expression, default: "Custom Form"),
                p("Message", "Instructions (optional)", .multilineExpression, default: ""),
                p("FieldsJSON", "Fields JSON array (key, label, type, default, options)", .multilineExpression, default: "[{\"key\":\"Name\",\"label\":\"Full Name\",\"type\":\"text\",\"default\":\"\"},{\"key\":\"Confirm\",\"label\":\"Proceed\",\"type\":\"checkbox\",\"default\":\"true\"}]", req: true),
                p("SubmitLabel", "Submit button label", .expression, default: "Submit")
            ],
            outputs: [out("CustomFormData", "CustomFormData", .customObject), out("ButtonPressed", "ButtonPressed", .text)]),

        // MARK: Clipboard
        act("clipboard.get_text", "Get clipboard text", "Clipboard.GetText", .clipboard, "Read plain text from the macOS pasteboard",
            outputs: [out("ClipboardText", "ClipboardText", .text)]),
        act("clipboard.set_text", "Set clipboard text", "Clipboard.SetText", .clipboard, "Copy text onto the macOS pasteboard",
            params: [p("Text", "Clipboard text", .multilineExpression, req: true)]),
        act("clipboard.clear", "Clear clipboard", "Clipboard.Clear", .clipboard, "Clear all contents from the macOS pasteboard"),

        // MARK: Text
        act("text.append_line", "Append line to text", "Text.AppendLine", .text, "Append a new line to an existing text value",
            params: [
                p("Text", "Original text", .multilineExpression, default: ""),
                p("LineToAppend", "Line to append", .expression, req: true)
            ],
            outputs: [out("Result", "Result", .text)]),
        act("text.get_subtext", "Get subtext", "Text.GetSubtext", .text, "Extract a substring starting at an index",
            params: [
                p("Text", "Original text", .expression, req: true),
                p("StartMode", "Start index mode", .dropdown([DropdownOption("Start of text"), DropdownOption("Character position")]), default: "Character position"),
                p("StartIndex", "Start index (0-based)", .expression, default: "0", when: ParameterCondition("StartMode", in: ["Character position"])),
                p("LengthMode", "Length mode", .dropdown([DropdownOption("End of text"), DropdownOption("Number of chars")]), default: "Number of chars"),
                p("Length", "Number of characters", .expression, default: "10", when: ParameterCondition("LengthMode", in: ["Number of chars"]))
            ],
            outputs: [out("Subtext", "Subtext", .text)]),
        act("text.crop", "Crop text", "Text.CropText", .text, "Extract text before, after, or between delimiter flags",
            params: [
                p("Text", "Original text", .multilineExpression, req: true),
                p("Mode", "Mode", .dropdown([DropdownOption("Get text before flag"), DropdownOption("Get text after flag"), DropdownOption("Get text between two flags")]), default: "Get text between two flags"),
                p("StartFlag", "Start flag", .expression, req: true, when: ParameterCondition("Mode", in: ["Get text after flag", "Get text between two flags"])),
                p("EndFlag", "End flag", .expression, req: true, when: ParameterCondition("Mode", in: ["Get text before flag", "Get text between two flags"])),
                p("IgnoreCase", "Ignore case", .boolean, default: "False")
            ],
            outputs: [out("CroppedText", "CroppedText", .text), out("IsFlagFound", "IsFlagFound", .boolean)]),
        act("text.pad", "Pad text", "Text.PadText", .text, "Pad text left or right to reach a target length",
            params: [
                p("Text", "Text to pad", .expression, req: true),
                p("PadDirection", "Pad", .dropdown([DropdownOption("Left"), DropdownOption("Right")]), default: "Left"),
                p("PaddingChar", "Text for padding", .expression, default: "0"),
                p("TotalLength", "Total length", .expression, default: "5")
            ],
            outputs: [out("PaddedText", "PaddedText", .text)]),
        act("text.trim", "Trim text", "Text.Trim", .text, "Strip leading and/or trailing whitespace",
            params: [
                p("Text", "Text to trim", .expression, req: true),
                p("TrimMode", "What to trim", .dropdown([DropdownOption("Both ends"), DropdownOption("Start only"), DropdownOption("End only")]), default: "Both ends")
            ],
            outputs: [out("TrimmedText", "TrimmedText", .text)]),
        act("text.reverse", "Reverse text", "Text.Reverse", .text, "Reverse character order of a text string",
            params: [p("Text", "Text to reverse", .expression, req: true)],
            outputs: [out("ReversedText", "ReversedText", .text)]),
        act("text.change_case", "Change text case", "Text.ChangeCase", .text, "Convert text to UPPER, lower, Title, or Sentence case",
            params: [
                p("Text", "Text to convert", .expression, req: true),
                p("CaseType", "Convert to", .dropdown([DropdownOption("Upper case"), DropdownOption("Lower case"), DropdownOption("Title case"), DropdownOption("Sentence case")]), default: "Upper case")
            ],
            outputs: [out("Text", "Text", .text)]),
        act("text.to_number", "Convert text to number", "Text.ToNumber", .text, "Parse numeric string into a Number variable",
            params: [p("Text", "Text to convert", .expression, req: true)],
            outputs: [out("Number", "TextAsNumber", .number)]),
        act("text.from_number", "Convert number to text", "Text.FromNumber", .text, "Format a number into text with decimal precision",
            params: [
                p("Number", "Number to convert", .expression, req: true),
                p("DecimalPlaces", "Decimal places", .number, default: "2"),
                p("UseThousandsSeparator", "Use thousands separator", .boolean, default: "False")
            ],
            outputs: [out("FormattedNumber", "FormattedNumber", .text)]),
        act("text.to_datetime", "Convert text to datetime", "Text.ToDateTime", .text, "Parse a date/time string into a DateTime variable",
            params: [
                p("Text", "Text to convert", .expression, req: true),
                p("CustomFormat", "Custom format (optional, e.g. yyyy-MM-dd)", .expression, default: "")
            ],
            outputs: [out("DateTime", "TextAsDateTime", .dateTime)]),
        act("text.from_datetime", "Convert datetime to text", "Text.FromDateTime", .text, "Format a DateTime variable into text",
            params: [
                p("DateTime", "Datetime to convert", .expression, default: "%CurrentDateTime%", req: true),
                p("Format", "Format pattern", .expression, default: "yyyy-MM-dd HH:mm:ss")
            ],
            outputs: [out("FormattedDateTime", "FormattedDateTime", .text)]),
        act("text.random", "Create random text", "Text.CreateRandom", .text, "Generate random alphanumeric text or password",
            params: [
                p("Length", "Length", .expression, default: "12"),
                p("UseUppercase", "Use uppercase letters", .boolean, default: "True"),
                p("UseLowercase", "Use lowercase letters", .boolean, default: "True"),
                p("UseDigits", "Use digits", .boolean, default: "True"),
                p("UseSymbols", "Use symbols", .boolean, default: "False")
            ],
            outputs: [out("RandomText", "RandomText", .text)]),
        act("text.join", "Join text", "Text.JoinText", .text, "Concatenate a List into a single string with delimiter",
            params: [
                p("List", "List to join", .expression, default: "%List%", req: true),
                p("Delimiter", "Delimiter", .expression, default: ",")
            ],
            outputs: [out("JoinedText", "JoinedText", .text)]),
        act("text.split", "Split text", "Text.SplitText", .text, "Split a string into a List by delimiter or regex",
            params: [
                p("Text", "Text to split", .expression, req: true),
                p("DelimiterType", "Delimiter type", .dropdown([DropdownOption("Standard"), DropdownOption("Custom"), DropdownOption("Regular expression")]), default: "Standard"),
                p("StandardDelimiter", "Standard delimiter", .dropdown([DropdownOption("New line"), DropdownOption("Space"), DropdownOption("Tab")]), default: "New line", when: ParameterCondition("DelimiterType", in: ["Standard"])),
                p("CustomDelimiter", "Custom delimiter or Regex", .expression, default: ",", when: ParameterCondition("DelimiterType", in: ["Custom", "Regular expression"]))
            ],
            outputs: [out("TextList", "TextList", .list)]),
        act("text.parse", "Parse text", "Text.ParseText", .text, "Search for plain or regex matches and return positions/matches",
            params: [
                p("Text", "Text to parse", .multilineExpression, req: true),
                p("TextToFind", "Text or regex pattern", .expression, req: true),
                p("IsRegEx", "Is regular expression", .boolean, default: "True"),
                p("FirstOccurrenceOnly", "First occurrence only", .boolean, default: "False"),
                p("IgnoreCase", "Ignore case", .boolean, default: "False")
            ],
            outputs: [out("Match", "Match", .text), out("Matches", "Matches", .list), out("Position", "Position", .number)]),
        act("text.replace", "Replace text", "Text.Replace", .text, "Replace plain or regex occurrences in text",
            params: [
                p("Text", "Text to parse", .multilineExpression, req: true),
                p("TextToFind", "Text to find", .expression, req: true),
                p("ReplaceWith", "Replace with", .expression, default: ""),
                p("IsRegEx", "Use regular expressions", .boolean, default: "False"),
                p("IgnoreCase", "Ignore case", .boolean, default: "False")
            ],
            outputs: [out("Replaced", "Replaced", .text)]),
        act("text.escape_regex", "Escape text for regex", "Text.EscapeTextForRegex", .text, "Escape special regular expression characters in text",
            params: [p("Text", "Text to escape", .expression, req: true)],
            outputs: [out("EscapedText", "EscapedText", .text)]),
        act("text.recognize_entities", "Recognize entities in text", "Text.RecognizeEntities", .text, "Use Apple NaturalLanguage NLTagger to extract names, places, and organizations",
            params: [p("Text", "Text", .multilineExpression, req: true)],
            outputs: [out("Entities", "RecognizedEntities", .dataTable)]),

        // MARK: Date time
        act("datetime.current", "Get current date and time", "DateTime.GetCurrentDateTime", .dateTime, "Retrieve the current local or UTC date and time",
            params: [
                p("TimeZone", "Retrieve", .dropdown([DropdownOption("Current date and time"), DropdownOption("Current date only"), DropdownOption("UTC date and time")]), default: "Current date and time")
            ],
            outputs: [out("CurrentDateTime", "CurrentDateTime", .dateTime)]),
        act("datetime.add", "Add to datetime", "DateTime.Add", .dateTime, "Add or subtract seconds, minutes, hours, days, months, or years",
            params: [
                p("DateTime", "Datetime", .expression, default: "%CurrentDateTime%", req: true),
                p("AddValue", "Add", .expression, default: "1", req: true),
                p("TimeUnit", "Time unit", .dropdown([DropdownOption("Seconds"), DropdownOption("Minutes"), DropdownOption("Hours"), DropdownOption("Days"), DropdownOption("Months"), DropdownOption("Years")]), default: "Days")
            ],
            outputs: [out("ResultedDate", "ResultedDate", .dateTime)]),
        act("datetime.subtract", "Subtract dates", "DateTime.Subtract", .dateTime, "Compute the difference between two dates",
            params: [
                p("FromDate", "From date", .expression, req: true),
                p("SubtractDate", "Subtract date", .expression, req: true),
                p("DifferenceUnit", "Get difference in", .dropdown([DropdownOption("Seconds"), DropdownOption("Minutes"), DropdownOption("Hours"), DropdownOption("Days")]), default: "Days")
            ],
            outputs: [out("TimeDifference", "TimeDifference", .number)])
    ]
}
