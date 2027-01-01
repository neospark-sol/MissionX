# Websites and places

The pictures show sample content.

## Open a website

![The panel that shows the address before Safari opens it](images/website-review.png)

Say or type “Open OzBargain in Chrome and search for Hisense TV”, “Go to github.com”, “Search YouTube for kettle reviews” or “Open Safari and search for tide times”. This works by voice, in **Type to MissionX**, in the App Library search field and in **Find Work**. Name a browser, or leave it out to use your default browser. Any browser that macOS lists for web addresses can be named. MissionX checks the browser’s signature, as it does before opening any app, and hands the address to that browser only.

One panel appears before anything opens. It shows the site, the host, the whole address and the browser, with **Open** and **Cancel**. Return chooses Open and Escape cancels. If you are working in another app when the panel appears, those keys stay with that app until you click the panel, and the panel says so. Opening the address is all MissionX does. It never types into a page, presses anything in it, signs in or reads it.

MissionX finds the address in one of three ways:

- **A site it knows.** A built-in list of 40 well-known sites holds each site’s front page and, where the site has one, the address of its own search. Small misspellings such as “ozbagain” or “chroem” are matched, and the panel then shows what you wrote so you can check the site.
- **An address you give.** “Open example.com/news” opens that address with `https`. Only `http` and `https` addresses with a named host open. An address with a user name or an `@`, a port, a space, a `?` or a `#`, or a numeric, local or encoded host is refused, and nothing is searched for in its place. These checks read the address as written. They cannot tell where a name leads on your network.
- **Any other name.** MissionX never makes an address out of a name it does not know. It opens a web search for the name and your words, and the panel says so. A known site without a search address of its own gets a web search kept to that site. Choose Google, DuckDuckGo or Bing in **Web Search With** in the menu.

The address is always built by MissionX from those checked parts. Search words are encoded as one value, so they cannot add another address, a path or a second query.

Plain code reads the request, so the panel needs no model. While the panel is showing, the AI model in use is asked one thing, and only when there are search words or a site name the list did not match: is anything misspelt? It may pick a site from the built-in list, and it may respell the search words. MissionX accepts a respelling only when each word changes by a letter or two. It appears as **Did you mean …?** with **Use This**, and nothing changes unless you choose it. No address is ever taken from a model. Jev answers with fixed options, so it is asked only to match a site name.

What leaves the Mac:

- **For the spelling question,** the search words go to the AI model in use, and so does a site name that is not in the built-in list. This happens when the panel appears, before you choose Open or Cancel. A known site’s name and an address you typed are never sent. With a model server on this Mac, or Apple’s model, the words stay on the Mac. With Luna they leave the Mac for that request. Jev is sent only a site name that is not in the list. A request for a known site with no search words asks nothing.
- **When you choose Open,** your browser loads the address. The site, or the search engine for a web search, then receives the search words, as it would if you typed them there. MissionX itself contacts no website and keeps no list of what you opened.

A spoken request that is unfinished, or that has a risky word in it such as pay, bank, password or sign in, stops for review first, like any other spoken request. A bare name that is also an installed app opens the app: “Open Spotify” opens the Spotify app if you have it, and “Open the Spotify website” opens the site. A connected chat cannot open a website unless you switch on advanced features in the menu and unlock them, as [Advanced features from a chat](advanced-features.md) explains. Turn the whole feature off with **Open Websites on Request** in the menu. It is on by default.

## Go to a place inside an app

![My Places with three saved places](images/my-places.png)

Say or type “Open the Marketing channel in Teams”, “Go to the Finance site in SharePoint” or “Open my OneDrive Documents folder”. This works by voice, in **Type to MissionX** and in **Find Work**. It works for places you have saved in **My Places**, which is in the MissionX menu.

To save a place:

1. Copy its link in the app. In Teams and Slack, use **Copy link** on the channel, chat or message. For SharePoint and OneDrive, copy the address from your browser’s address bar.
2. Open **My Places…** in the MissionX menu and paste the link. MissionX shows what the link is, for example “Teams channel”, and the address it is saved as.
3. Give it a name, such as “Marketing”, and choose **Save Place**.

MissionX learns your team, channel and site names only this way. It never reads Teams, Slack, SharePoint or OneDrive to find them.

One panel appears before anything opens. It shows the place’s name, the whole address and the app or browser that will receive it, with **Open** and **Cancel**. Opening the address is all MissionX does. It never types, presses anything, signs in, sends a message or reads what is there. The place opens in your own app or browser, under your own sign-in, so you see only what your account can already see.

How the address is made:

- **From a pattern, never from the pasted link.** MissionX holds a short list of link patterns, each read from the vendor’s own documentation. The scheme, the host and the fixed parts of the path are written in MissionX. Only the named gaps change, such as a channel ID or a site name, and each value is checked for its shape and encoded as one value. So a value cannot add another host, climb out of its path or add a second query item.
- **Only the checked values are kept.** When you paste a link, MissionX keeps the values of the pattern’s gaps and drops everything else. My Places tells you what was left out. From a SharePoint or OneDrive address it keeps the folder on show (the `id` item) when that is a plain path inside the same site or the same person’s files, and the number of a list item on show (the `ID` item). It leaves out the rest after `?`.
- **Links that do more than go somewhere are refused.** A Teams link that starts a call, opens the meeting form or fills in a message, and Slack’s share dialog, have no pattern, so they cannot be saved. In SharePoint and OneDrive, system pages (any part of the path that starts with `_`, such as the sign-out page) and the pages that add or edit a list item are refused. The one exception is the OneDrive files view that your address bar shows.

The patterns today:

| App | Places | Opens in |
| --- | --- | --- |
| Microsoft Teams | A channel, a team, a chat, a message | Teams, or your browser if Teams is not installed |
| Slack | A channel or a direct message by its IDs, a copied channel or message link | Slack for the first two, where a channel falls back to your browser if Slack is not installed. Your browser for a copied link |
| SharePoint | A site, or a folder or page inside it | Your browser |
| OneDrive | Your files, or a folder in them | Your browser |

Two app schemes are allowed besides `https`: `msteams:` for Teams and `slack:` for Slack. They are used only by these patterns, never for an address you type or say. MissionX hands such a link to that one app, and only after checking that the app is installed, declares the scheme and has a valid signature. Otherwise the place’s web address opens in your default browser, or the panel says the place opens only in that app.

A request is read as a place only when it names the app and exactly one saved place of that app has the name. A small misspelling is matched when it points at one place, and so is a kind word that does not fit, such as “the Marketing chat” for a channel. The panel then shows what you wrote, so you can check the place. Anything else goes where it went before: “Open Teams” opens Teams, “Open calendar in Teams” goes to Calendar, and a request for a place you have not saved is read as it was before, so MissionX never guesses a link for it. A name you saved exactly comes first: if you save a Teams place called “Calendar”, “Open Calendar in Teams” shows that saved place for approval. A near match never does: with a place called “Calendars”, “Open calendar in Teams” still goes to Teams’ own Calendar. A spoken request that is unfinished or has a risky word in it stops for review first, like any other. A connected chat cannot open a place unless you switch on advanced features in the menu and unlock them, as [Advanced features from a chat](advanced-features.md) explains.

What leaves the Mac:

- **Nothing, for a request that matches a saved place.** Plain code matches the name against My Places, and no model is asked, whichever AI model you chose. The My Places list is never sent to the AI model in use. A connected chat can list the saved names, never the addresses, only while you have unlocked advanced features for it. A spoken request that does not match a saved place is handled like any other spoken request, so its words go to the AI model in use as described under [Choose the AI model](models.md).
- **When you choose Open,** the app or browser loads the address, and Microsoft or Slack receives it as it would if you clicked the link yourself. MissionX itself contacts no service.

My Places is kept in `~/Library/Application Support/<bundle-id>/places.json`, readable only by your account. It holds each name and the checked values, such as a channel ID. Names are readable, so choose a non-sensitive label. If the file is edited by hand, every value is checked again before it is used, and an entry that fails is ignored. When you choose Open, MissionX checks once more that the place is still in My Places and that the app is still the same checked app. With no places saved, nothing about MissionX changes.
