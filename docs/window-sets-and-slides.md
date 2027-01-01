# Window Sets and Slides

The pictures show sample content.

![The New set screen before any windows are chosen](images/window-sets-new.png)

## Window Sets

A set is a named group of windows from any apps. One click or key brings the whole group to the front, over everything else. MissionX follows each window itself, so a set still works after a title changes, a tab is switched or a window is moved.

**Make a set.** Choose **Sets**, or **Window Sets → Manage Sets…** in the menu bar. Pick a suggested word that appears across apps, or type a project or app name and choose **Select matches**. On any window, **Everything like this** selects the windows that share its words, the windows of the same app, or both. Check the list, name the set and click **Save Set**. You can save up to 24 sets of 32 windows each, and a window can be in several sets. Open a set to add or remove windows, rename it or delete it. Your windows stay open.

![A set named Trip Planning with four windows from four apps](images/window-set.png)

**Bring it forward.** Click **Bring Forward**, choose the set in the **Window Sets** menu, or press **Control-Option-1** to **Control-Option-9** for the first nine sets in the list. The windows keep their order. Minimised windows in the set open and hidden apps show again. Other windows are not minimised, hidden or moved. A short notice says what came forward.

**Go back.** Press **Control-Option-0** or choose **Go Back**. The windows that were in front return to the front, and windows the set opened are minimised or hidden again. An app that has opened another window since then is not hidden. The notice says how many windows were put back and how many could not be. Up to 80 windows are raised, the front ones first. This is one step, and it is forgotten when MissionX quits.

**Windows that do not come forward.** A window on another desktop or in full screen stays there and is listed as **On another desktop**. A closed window is listed as **Not open**. If you open it again with the same title, MissionX finds it. If several windows have that title, it is listed as **More than one match**, because MissionX never guesses between them. After its app restarts, a window is found by its latest title in the same way. A window with no title, or with the same title as another window of its app, is remembered only while it stays open. MissionX does not reopen documents.

**Restore a layout.** Choose **Restore Layout…**, or say “Resume” followed by the set name, to move and resize the windows to where they were when you added them. Check the list before confirming. Minimised windows, unavailable displays and windows on another desktop are skipped.

**What is stored.** The set names, app identifiers, display identifiers, relative positions, salted hashes of window titles, window numbers, process ids and process start times. No titles are stored. Chat tools still call sets workspaces.

## Slides

![A slide show on the first of four windows, with Keep and Close at the bottom](images/slides.png)

Slides show windows from any apps one at a time over the whole screen, so you can look through them, pick one or tidy up.

**Start.** Open a set and choose **Slide Show**. Or start from one window: choose **Similar Slides** next to **Switch** in an app’s window view, or **Everything like this → Show as slides** when you make a set. Similar means the same app, or shared words in the titles. The window you chose comes first. Plain rules on this Mac compare the titles. No AI model sees them.

| Key | What it does |
| --- | --- |
| Left, Right | Go to the window before or after |
| Space | Play or pause. Each window shows for 4 seconds, and playing stops at the last one |
| Return | Leave the slides and open this window. Nothing is closed |
| K | Mark to keep. Press again to clear |
| C | Mark to close. Press again to clear |
| Escape | Leave with everything as it was. Marks are dropped |

Each key has a button on the screen too. Playing pauses when you move to another app, the screen locks or the Mac sleeps.

**What closes, and when.** C only marks a window. Nothing closes until the last page, which lists the exact windows with their slide numbers. Go past the last window or choose **Finish** to reach it, then choose **Close Windows** or **Leave Without Closing**. No key is set for the close button, and Return never presses it. MissionX then presses each window’s own close button, one at a time. A window with several tabs closes with all of them, as it does when you click its red button. If a marked window’s title changes, it may show something else now, so its Close mark is cleared and the slide says so. A window that changed, or that MissionX cannot check, is not closed. If a window stays open, for example to ask about saving, or MissionX cannot confirm that it closed, it leaves any question to you, skips the other marked windows of that app and goes on with the other apps. It never answers a save prompt and never quits an app. A notice says how many closed, and the MissionX window lists every one that may still be open.

**Pictures.** Slides show pictures of your windows when previews are on and MissionX has Screen Recording access. **Enable previews** asks for that access, and nothing asks before you click it. Without pictures you see the app icon and title, and everything else works the same. Minimised windows show an icon and title. Only the window on show and the ones beside it have a picture. Pictures stay in memory on this Mac and are dropped on the last page and when you leave.

Windows of a set that are not open or are on another desktop are left out, and the slides say how many.
