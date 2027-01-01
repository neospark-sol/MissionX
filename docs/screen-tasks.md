# Screen tasks

![A screen task asking before it presses the Scientific button in Calculator](images/screen-task-review.png)

Try “In Calculator, choose the mode for trigonometric functions, then click Show Sidebar.” For keyboard input, select an app in **App Library**, enter the task in its help field, and click **Do with AI**. Allow Accessibility and Screen Recording on your Mac. The app needs a standard, visible window in the unlocked session. Keep the target in front. Choose **Stop** on the floating panel to cancel the remaining steps.

MissionX checks the app’s signature, looks up its local help and reads one selected window with macOS Vision and Accessibility. The chosen AI model receives the task, app identifier, relevant help and filtered button and menu choices. Screenshots stay in memory on the Mac. The model selects one numbered control at a time. MissionX checks the same window, control, position and button image again before pressing. A single task can make up to four presses and expires after 150 seconds.

Known navigation menu paths and specific Calculator buttons can run automatically. Other controls need **Press once** on the Mac. Review the app and exact control before approving. There is no scripting interface for chats, and a screen task takes no positions or keystrokes from one. A chat can ask for typing, key presses or clicks only through a chain, as [Advanced features from a chat](advanced-features.md) explains, or in an app you allowed, as [App Control from chats](app-control.md) explains. A custom canvas without accessible controls, an ambiguous label, a protected app, a dialog, or an unexpected change of focus can stop a task. A press acknowledgement alone does not establish that the app completed the underlying work.
