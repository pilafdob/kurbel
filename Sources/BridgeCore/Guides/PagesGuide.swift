extension AppGuides {
    static let pages = AppGuide(
        id: "pages",
        uri: "kurbel://guides/pages",
        app: .pages,
        title: "Pages",
        aliases: ["doc", "docx", "epub", "document", "word processing"],
        summary: "Word-processing vs page-layout modes, paragraph styles, sections, auto TOC, EPUB publishing, Apple's built-in MCP server, and pages_export.",
        sections: [
            .init(
                id: "overview",
                title: "Core App Model & 2026 Creator Studio Features",
                body: #"""
                Apple Pages (Creator Studio) supports two fundamentally different document types:
                - **Word-Processing documents** (`Document` sidebar -> **Document Body** checked): text flows continuously across pages; new pages are created automatically. Best for reports, essays, articles, and books.
                - **Page Layout documents** (**Document Body** unchecked): freeform canvas where you place text boxes, images, and shapes manually and add pages explicitly. Best for posters, flyers, brochures, and newsletters.

                Core Apple concepts:
                - **Paragraph & Character Styles**: consistent formatting across the document. Editing a style and clicking **Update** restyles every matching paragraph.
                - **Sections**: created with **Insert > Section Break**, allowing independent headers, footers, and page numbering per section (Format/Document -> Section tab -> toggle *Match previous section*).
                - **Table of Contents (TOC)**: automatically generated and updated from chosen paragraph styles (**Document > TOC** tab, inserted via **Insert > Table of Contents**).
                - **EPUB Book Publishing**: export word-processing or book templates as reflowable or fixed-layout EPUB files for Apple Books.
                - **2026 Creator Studio features**: Content Hub templates/assets, context-aware **Intelligent Assistant (beta)** for drafting/restructuring/tone adjustment, and **Apple's built-in MCP server (macOS 27+)** for live edits on open documents.
                """#
            ),
            .init(
                id: "tools",
                title: "Kurbel Background Tools & Apple Built-in MCP",
                body: #"""
                Use Apple's built-in MCP server for reading/editing open documents, and Kurbel's `pages_export` for converting files on disk:

                - `iwork_servers()` — checks whether Pages is installed, running, and listening for MCP (`http://127.0.0.1:<port>/mcp`), and returns setup instructions (`claude mcp add --transport http pages <URL>`).
                - `pages_export(path?, format?, output, options?, wait_seconds?)` — exports a temporary copy of a `.pages`, `.docx`, `.doc`, or `.txt` file in the background (original untouched).
                  - `format`: `pdf`, `docx`, `epub`, `txt`, `rtf`.
                  - `options`: `image_quality`, `title` and `author` (for `epub`), `include_comments`.
                  - Long exports keep running after `wait_seconds` (default `45`, max `50`); call again with only `output` to poll status.
                """#
            ),
            .init(
                id: "workflows",
                title: "Recommended Step-by-Step Workflows",
                body: #"""
                ### Edit an Open Document (via Apple's Built-in MCP)
                1. Call `iwork_servers()` to check whether Pages' MCP server is active.
                2. If not enabled, ask the user to open Pages with a document, enable **Pages > Settings > General > Allow external assistants to connect**, copy the URL, and connect it to their agent (approve with Touch ID/password on first connection).
                3. Apply real **Paragraph Styles** (`Title`, `Heading`, `Heading 2`, `Body`) rather than manual bold/size overrides so Table of Contents generation and EPUB chapter splits work cleanly.

                ### Convert or Publish a Document
                - PDF for sharing/print: `pages_export(path: "/path/doc.pages", format: "pdf", output: "/path/doc-v1.pdf")`.
                - Word handoff: `pages_export(path: "/path/doc.pages", format: "docx", output: "/path/doc-v1.docx")`.
                - Apple Books / e-reader: `pages_export(path: "/path/book.pages", format: "epub", output: "/path/book-v1.epub", options: {"title": "Book Title", "author": "Author Name"})`.
                """#
            ),
            .init(
                id: "ui_and_shortcuts",
                title: "Menus, Inspectors & Official Keyboard Shortcuts",
                body: #"""
                Essential official Pages keyboard shortcuts:
                - `Cmd+N` / `Cmd+O` / `Cmd+S` — New / Open / Save
                - `Cmd+Z` / `Shift+Cmd+Z` — Undo / Redo
                - `Cmd+F` — Find
                - `Option+Cmd+I` — Show/Hide Format sidebar
                - `Shift+Cmd+Return` — Insert Page Break
                - `Option+Cmd+C` — Copy Style
                - `Option+Cmd+V` — Paste Style

                Key menu paths:
                - **Document** sidebar -> **Document Body** checkbox (switch Word-Processing vs Page Layout)
                - **Insert > Section Break** — independent headers, footers, page numbers
                - **Document > TOC** + **Insert > Table of Contents** — automatic TOC from paragraph styles
                - **File > Export To > EPUB…** — configure title, author, cover, reflowable vs fixed layout
                """#
            ),
            .init(
                id: "pitfalls",
                title: "Known Limits, Safety Rules & Common Traps",
                body: #"""
                - **Unchecking Document Body discards flowing body text**: confirm whether a document is Word-Processing or Page Layout before restructuring it.
                - **Manual formatting breaks TOC & EPUB**: manually bolded/enlarged text is ignored by the TOC generator — always use real Paragraph Styles.
                - **Password-protected documents**: `pages_export` times out if Pages prompts for a password or dialog while opening the working copy.
                - **Apple's MCP server requirements**: Pages must remain open with a document open, requires macOS 27+ and an active Creator Studio subscription, and requires Touch ID/password approval on first connection.
                - **Never overwrite**: always pick a new output path for `pages_export`.
                """#
            ),
            .init(
                id: "sources",
                title: "Official Apple Documentation References",
                body: #"""
                - Pages User Guide for Mac: https://support.apple.com/guide/pages/
                - Apple Creator Studio newsroom (Oct 2026): https://www.apple.com/newsroom/2026/10/apple-creator-studio-adds-powerful-new-ai-features-and-even-more-creative-tools/
                """#
            ),
        ]
    )
}
