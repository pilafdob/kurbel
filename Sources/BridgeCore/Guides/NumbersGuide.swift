extension AppGuides {
    static let numbers = AppGuide(
        id: "numbers",
        uri: "kurbel://guides/numbers",
        app: .numbers,
        title: "Numbers",
        aliases: ["spreadsheet", "xlsx", "csv", "tables", "pivot"],
        summary: "Multi-table freeform canvas, Header/Footer rows, token-based Formula Editor, Categories, Pivot Tables, Apple's built-in MCP server, and numbers_export.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Apple Numbers (Creator Studio) differs from Excel in a key structural way:
                - **Freeform Canvas with Multiple Tables**: each sheet is a blank canvas holding multiple independent, movable **tables**, charts, text boxes, and shapes — NOT a single infinite grid.
                - **Header Rows, Header Columns & Footer Rows** (**Format > Table**): stay visible when scrolling and automatically provide readable names inside formulas.
                - **Token-Based Formula Editor**: typing `=` in a cell (or clicking `ƒ`) opens the Formula Editor, displaying cell references as pill tokens (`SUM`, `AVERAGE`, `IF`, etc.). Highlighting any range shows instant summary stats (sum, avg, min, max) along the bottom bar.
                - **Smart Categories** (**Organize > Categories**): groups matching rows under collapsible headers with per-group summary rows (up to 5 hierarchy tiers: 1 main category + up to 4 subcategories).
                - **Pivot Tables** (**Table > Create Pivot Table**): cross-tabulates and aggregates large tables non-destructively by dragging fields into **Rows**, **Columns**, and **Values** in the Organize sidebar.
                - **Charts**: 2D, 3D, and Interactive charts (column, bar, line, area, pie, donut, radar, scatter, bubble) linked live to table cells.
                - **2026 Creator Studio features**: Content Hub templates, context-aware **Intelligent Assistant (beta)** that analyzes data and suggests charts with one-tap previews, and **Apple's built-in MCP server (macOS 27+)** for live edits on open spreadsheets.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Use Apple's built-in MCP server for editing open spreadsheets, and Kurbel's `numbers_export` for converting files on disk:

                - `iwork_servers()` — checks whether Numbers is installed, running, and listening for MCP (`http://127.0.0.1:<port>/mcp`), and returns setup instructions (`claude mcp add --transport http numbers <URL>`).
                - `numbers_export(path?, format?, output, options?, wait_seconds?)` — exports a temporary copy of a `.numbers`, `.xlsx`, `.xls`, or `.csv` file in the background (original untouched).
                  - `format`: `pdf`, `xlsx`, `csv`.
                  - `options`:
                    - `exclude_summary_worksheet`: `true` removes Numbers' extra table-of-contents summary sheet when exporting to `.xlsx`.
                    - `include_comments`: include comments in the export.
                  - Long exports keep running after `wait_seconds` (default `45`, max `50`); call again with only `output` to poll status.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Edit or Analyze an Open Spreadsheet (via Apple's Built-in MCP)
                1. Call `iwork_servers()` to check whether Numbers' MCP server is active.
                2. If not enabled, ask the user to open Numbers with a document, enable **Numbers > Settings > General > Allow external assistants to connect**, copy the URL, and connect it to their agent (approve with Touch ID/password on first connection).
                3. Give each table a clear name, explicit Header Rows/Columns, and Footer Rows for totals. Use **Categories** or **Pivot Tables** to summarize data without mutating raw source rows.

                ### Export for Excel or Data Pipelines
                - For Excel collaborators: `numbers_export(path: "/path/budget.numbers", format: "xlsx", output: "/path/budget-v1.xlsx", options: {"exclude_summary_worksheet": true})`.
                - For CSV pipelines: `numbers_export(path: "/path/data.numbers", format: "csv", output: "/path/data-v1.csv")`.
                - For polished reports: `numbers_export(path: "/path/report.numbers", format: "pdf", output: "/path/report-v1.pdf")`.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Numbers keyboard shortcuts:
                - `=` — Open Formula Editor inside selected cell
                - `Tab` — Move one cell right
                - `Return` — Move one cell down
                - `Option+Enter` — Edit cell content
                - `Cmd+Enter` or `Return` — Finish editing cell
                - `Option+Cmd+I` — Show/Hide Format sidebar

                Key UI paths:
                - **Format > Table** — set Header Rows, Header Columns, and Footer Rows.
                - **Organize > Categories** — group rows hierarchically (up to 5 tiers) with summary rows.
                - **Table > Create Pivot Table** — place on a New Sheet or Current Sheet and configure in the Organize sidebar.
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Multi-table sheets vs Excel's single grid**: never assume `A1:Z100` identifies a sheet unambiguously — always consider which named table holds the data.
                - **Extra summary worksheet in `.xlsx` exports**: pass `options: {"exclude_summary_worksheet": true}` when Excel recipients expect only the data worksheets.
                - **CSV exports with multiple tables**: multi-table sheets export separate CSV files into a folder rather than a single flat file; keep one table per sheet when a single CSV is required.
                - **Password-protected files**: `numbers_export` times out if Numbers prompts for a password or dialog.
                - **Apple's MCP server requirements**: Numbers must remain open with a document open, requires macOS 27+ and an active Creator Studio subscription, and requires Touch ID/password approval on first connection.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Numbers User Guide for Mac: https://support.apple.com/guide/numbers-mac/welcome/mac
                - Numbers Guide Hub: https://support.apple.com/guide/numbers/
                - Apple Creator Studio newsroom (Oct 2026): https://www.apple.com/newsroom/2026/10/apple-creator-studio-adds-powerful-new-ai-features-and-even-more-creative-tools/
                """#
            ),
        ]
    )
}
