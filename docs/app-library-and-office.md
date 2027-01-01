# App Library and Office

The pictures show sample content.

## App Library and Help

![App Library with Calculator selected, its actions and a quick guide](images/app-library.png)

Open **App Library** from the menu bar or **Library** from the floating assistant. Search the left column for an installed app or a task. Select an app to see its quick guide, actions and official help link when available. Use the second search field for a question about that app. Try “Search help in Calculator for scientific”, “Open Outlook Calendar” or “Open Teams search” from the floating assistant.

MissionX scans Applications on the system, in the main Applications folder and in your home folder, including two levels of subfolders. It also recognises Finder and the system copy of Safari. Duplicate bundle identifiers, helper processes and arbitrary executable paths are excluded. Opening an app requires a verified signature. Opening a signed app can run its normal startup behaviour. App-specific menus depend on the installed version, language and current window. A reported shortcut confirms only that the shortcut was sent.

Search looks in the local guide, optional AI tips and the selected Apple app’s cached Mac Help book when available. macOS may change or omit those indexes. Try **Search in Help Viewer** for registered books or the vendor link when no topic matches. Matching actions are fixed navigation commands. A help article can suggest an action but cannot add or execute one. An authenticated chat can request an action after looking it up. Arbitrary clicks, user-supplied keystrokes, and sending messages are outside these tools. [App Control from chats](app-control.md) is separate and off by default.

**Learn with AI** is optional. It asks the AI model in use, except Jev, which cannot write tips. The prompt includes the selected app name and bundle ID. With a model server on this Mac, or Apple’s model, the request stays on the Mac. With Luna it uses a signed-in Codex CLI installed in a standard Homebrew location at low reasoning effort, and runs in a temporary folder with read-only sandboxing, shell tools, plugins, apps and web search disabled. Tips are stored locally for the app version until removed and can be searched by authorised clients. Treat them as suggestions. The built-in guides, Mac Help search and navigation work without a model.

## Office guides and visual controls

![Office guides with a new Word document being prepared](images/office-guides.png)

Choose **Office Guides** from the menu bar or **Office** in the assistant. The local index has 19 English guides for Microsoft Word, Excel and PowerPoint on Mac. Search across apps, or select an app icon and choose a task. Each guide includes steps and a link to Microsoft Support. If Apple Intelligence is available, **Suggest guide on this Mac** sends only your question and the public guide titles and IDs to the on-device model. A suggestion opens an existing guide for review.

| Try typing or saying | What to do next |
| --- | --- |
| “Open Word” | MissionX opens Word and its quick guide. |
| “Create a Word document” | Give it a title and body. Choose **Save & Open .docx** and a new filename. |
| “Create an Excel workbook” | Paste comma-separated rows or a table with tabs. Cells are literal text, including numbers and formulas. |
| “Create a PowerPoint presentation” | Enter one slide per line, for example `Product launch \| What changes in June`. The file title is the fallback slide if the editor is empty. |
| “PowerPoint slide sorter” | Choose a presentation and click **View → Slide Sorter**. |
| “Save my Word document” | Choose the exact window and click **File → Save**. This can update an existing file immediately. |

New drafts stay in memory until you close Office Guides. Save them first. The new-file form never replaces a file. Choose a local folder to keep it off cloud drives. MissionX creates simple files without macros. Editing and saving inside Microsoft Office require whatever activation Microsoft requests. For edits in an existing document, select the edit guide, click the intended position and enter changes in Office. Follow any native save prompts.

**Scan window** briefly brings the selected window forward and uses Screen Recording permission to inspect it. MissionX uses Apple Vision locally to find a unique matching label. You can type another label, use **Zoom** for a larger view, or select a point yourself on the preview. Check the marker, then choose **Click marked point** to send a single click. This can activate whatever is at that point. A sent click is a request. Check the result in Office. The preview expires for clicking after one minute. MissionX checks focus, window identity, geometry, the target image and the window under the point again. If anything has moved, refresh and scan again. No screenshot is written to disk or returned to a chat client. Menus use Accessibility and English labels. Full-screen, minimised and some custom Office windows may be unavailable.
