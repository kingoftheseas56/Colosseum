# Feria Browser on desktop

Select **Feria** in the main world tabs. Type an address or a search. Use **Alt+F** in an open page for tabs, saved pages, history, downloads and settings. Feria uses Colosseum’s Qt WebEngine.

This guide covers a development build with Feria enabled. The release switch stays separate.

## Opening the browser

**Back to Colosseum** parks the page. Select **Feria** again to return to the most recent regular tab in the main window. Private tabs and separate windows stay separate. Closing the last tab leaves the browser. The next visit uses your startup choice.

While Feria is opening, press **Ctrl+T** for a tab, **Ctrl+Shift+N** for a private tab, **Ctrl+N** for a separate window or **Ctrl+Shift+T** to reopen a regular tab. The latest request wins. **Back** or **Esc** cancels it. A change of account also discards it.

**Ctrl+T** opens the same new-tab page in Feria and in separate browser windows. You can type immediately. In a separate window press **Esc** to leave the address bar and use the search field on the page. Shortcuts and history suggestions are hidden in private browsing. A saved site shortcut opens in the workspace of the window where you clicked it.

In **Settings → Home and startup → New tab shortcuts**, choose [My shortcuts or Most visited](https://support.google.com/chrome/answer/11032183?co=GENIE.Platform%3DDesktop&hl=en), or hide this row. My shortcuts shows the bookmarks you marked for new tabs. Most visited shows up to ten sites from this account’s regular browser history. It opens each site’s main address. Provider pages and private visits are excluded.

Most visited counts pages already in history and repeat visits while enabled. The more recent site wins a tie. Right-click a site or use **Shift+F10 → Hide from new tabs**. **Restore hidden sites** brings them back. Changing modes clears repeat counts and preserves your saved shortcuts. Clearing history removes suggestions and dismissals. Private start pages always omit this row.

In a regular tab, go to **Settings → Home and startup → On startup**. Choose what happens when you enter Feria with no regular tabs in the main window. Starting Colosseum leaves the pages parked.

- **New tab** is the default. **Home page** opens the address you saved for Alt+Home.
- **Continue where I left off** restores eligible pages from the previous run and focuses the most recently used one. The remaining pages wait for you to select them.
- Choose a **saved group** to start with its current list of pages. Removing that group returns the choice to New tab.

This follows [Chrome’s startup choices](https://support.google.com/chrome/answer/95314?hl=en&co=GENIE.Platform%3DDesktop). Feria saves addresses, names, tab groups and pins. Private tabs, provider spaces, detected sign-in links, submitted forms and pop-ups are excluded from automatic startup. An older session or failed page can still appear under **Restore previous tabs**. Reopening loads an address from scratch. It cannot recover unsaved work or a form body.

<details>
<summary>TV prototype only · Service sidebars</summary>

The TV interface is deferred. These controls are only available in the separate prototype.

Open a service on Feria home, reveal the toolbar at the top and choose its library icon, or press **Ctrl+Alt+B**. A Watchspace, Soundspace or Readspace is a live page for that service. The left sidebar lists the current service’s pages in the active browsing mode. **Ctrl+Shift+A** still finds pages across services. Standalone browser tabs keep their own right-hand library.

The page starts at full width. Once opened, the sidebar uses 232 pixels by default. Drag its right edge to resize it on a wide window, or use the chevron to retract it to a 48-pixel strip. On narrow windows it shrinks or hides automatically. Full-size viewing gives the page all the space. Returning restores the sidebar without reloading the page. Regular layout choices are remembered per service on this device. Private changes expire when the last private page closes.

Site permissions and page questions in a service space use a strip above the website. The website gets the space back when you answer or dismiss the prompt. On a wide page the permission, Remember option and buttons fit on one line.

Press **F10** and choose **Site controls** to switch off App layout or Arrow navigation for that service. Arrow navigation follows visible controls. The site keeps its own shortcuts, including arrows inside dialogs, form fields, players and supported readers. Feria keeps links in service footers available. Site controls and the sidebar use separate settings for regular and private spaces.

- **Ctrl+Alt+T** or the plus creates a space at the service’s home. The crossed eye opens a private space. **Alt+Home** returns to the service home in the current space.
- Choose the magnifying glass to search on a service that has a search route. Only Enter or the arrow sends the query to that service. Escape clears the draft.
- Right-click a space or use the keyboard Menu key to pin, group, duplicate, mute or move it to a window. A sidebar pin saves the current address as an account bookmark. Closing the page leaves the pin. Unpinning keeps the bookmark. Replacing the saved address removes the old pin. Private spaces have no sidebar pins.
- The folder button assigns the current page to a group. Reuse a name to join the group. Click the folder row to fold it. Right-click it to rename, ungroup or close its unpinned pages. Choosing **Stay** at a page’s leave prompt stops the remaining closes.

The links open the service itself. Examples include [Netflix series](https://www.netflix.com/browse/genre/83), [films](https://www.netflix.com/browse/genre/34399) and [My List](https://help.netflix.com/en/node/10523), [YouTube subscriptions](https://www.youtube.com/feed/subscriptions) and [Watch later](https://www.youtube.com/playlist?list=WL), [YouTube Music Explore](https://music.youtube.com/explore) and [Library](https://music.youtube.com/library), [Spotify Liked Songs](https://open.spotify.com/collection/tracks), and [MANGA Plus titles](https://mangaplus.shueisha.co.jp/manga_list) and [rankings](https://mangaplus.shueisha.co.jp/ranking). The site still handles account access, redirects and regional availability.

</details>

Use [Chrome’s link shortcuts](https://support.google.com/chrome/answer/157179?hl=en) on the bookmarks bar, new-tab shortcuts and links in the side library. **Ctrl+click** or middle-click opens a background tab. Add **Shift** to switch to it. **Shift+click** opens a separate window. A middle-click on a live tab closes that page and keeps any saved pin.

## Working with pages

| Action | Keys or control |
| --- | --- |
| Edit the address | Ctrl+L, Alt+D or F6 |
| Use the focused control’s menu | Menu or Shift+F10 on a tab, service space, bookmark or address. F10 opens browser options |
| Search settings | Ctrl+comma in a main browser tab. Ctrl+F while Settings is open |
| Search even when the term looks like a domain | Ctrl+K or Ctrl+E |
| Open typed input in a fresh tab | Alt+Enter, or Alt+Shift+Enter in the background |
| Complete a site name | Type a single name and press Ctrl+Enter for `www.name.com`, or Ctrl+Shift+Enter to open it in a new window |
| Find a browser command | In a tabbed window press F2 or type `>` in either address field. Try `> task memory` or `> share qr`. Commands follow the focused window |
| Calculate locally | Type `= (22 + 8) * 4`. Enter selects the answer so you can copy it |
| Search personal lists | Type `@tabs`, `@bookmarks`, `@reading` or `@history` and a few words in the address field. Shift+Delete removes a selected history suggestion |
| Keep a list beside the page | Ctrl+Alt+B opens the side panel for tabs, bookmarks, the reading list and visits |
| Back or forward | Alt+Left or Alt+Right. Use the mouse Back and Forward buttons over a web page. Right-click a navigation arrow to jump through that page’s history |
| Reload, or reload without the cache | Ctrl+R or F5, Ctrl+Shift+R or Ctrl+F5 |
| [Find](https://help.vivaldi.com/desktop/tools/find-in-page/) | Ctrl+F. F3 or Ctrl+G moves forward, Shift+F3 or Ctrl+Shift+G moves back. Use **Aa** or Alt+C to [match case](https://doc.qt.io/qt-6/qml-qtwebengine-webengineview.html#findText-method) on a web page |
| Zoom | Ctrl+plus, Ctrl+minus, Ctrl+wheel. Ctrl+0 resets |
| Browser home | Alt+Home. Choose an address in Settings or leave the field empty for a new tab |
| Read a page | F9 or the book button. You can also select text and choose reading mode in the page menu |
| Listen in reading mode | Read aloud, then Play. Ctrl+Shift+U starts, pauses or resumes speech |
| Share a link | Ctrl+Alt+S or right-click a page, link or highlighted passage. Check the address, then copy it or make a QR code |
| Take a screenshot | Ctrl+Shift+S on a browser page. Drag to crop, then copy the image or save a PNG |
| Save a copy | Ctrl+S for a web archive, complete HTML or HTML alone |
| Open a file | Ctrl+O in the main browser, then paste a local path or choose Browse. Outside a browser tab, Colosseum keeps its Open Media shortcut |
| Print | Ctrl+P opens a preview. Save as PDF or choose an available system printer |
| View page source | Ctrl+U. Use Ctrl+F in the source window to search the markup |
| Open developer tools | F12 or Inspect on a web page. Ctrl+Shift+I opens developer tools on a standalone browser tab and keeps the video statistics shortcut in provider spaces |

**Quick commands** search the actions available for the current tab. Type a few words and press Enter to use the first match, or choose with the arrow keys. The calculator supports parentheses, decimals, percentages and the four basic operations. It rounds to 14 significant digits. Input starting with `>` or `=` stays local, even if incomplete. Start a query with `?` to search the web for those characters. The interaction draws on [Vivaldi Quick Commands](https://help.vivaldi.com/desktop/shortcuts/quick-commands/).

**Share link** shows the destination before copying. You can remove known campaign parameters from the copy while leaving your page and bookmarks intact. Some sites need those parameters, so check the result. For a [link to highlighted text](https://support.google.com/chrome/answer/10256233?hl=en), select up to 512 characters in one paragraph. The link includes those words. [Text fragments](https://developer.mozilla.org/en-US/docs/Web/URI/Reference/Fragment/Text_fragments) may fail on a dynamic page or point to an earlier occurrence of the same words.

Choose **Show QR code** to scan, copy or save a PNG. The [QR encoder](https://www.nayuki.io/page/qr-code-generator-library) runs locally. Addresses over 720 encoded bytes remain available as links. Feria declines recognizable sign-in routes and credential parameters, but any link can contain personal information. Check the destination before sharing. Images and copied links can outlast a private tab.

The reader extracts selectable text from the current document locally. Adjust font, line width and colors without changing the website. Dynamic sites, canvas content, protected frames and documents without enough readable text may have no reading view.

On Windows, **Read aloud** uses installed Microsoft desktop voices through the [local speech API](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ms719576%28v%3Dvs.85%29). Select a passage in the reader before pressing Play to hear just that selection. Adjust the voice or speed and use the arrows to move between sentences. The reader follows the highlighted passage. Find, closing the controls, leaving the document or exiting the reader stops speech. Available voices depend on the computer. This follows [Edge’s reading controls](https://support.microsoft.com/en-us/edge/use-immersive-reader-in-microsoft-edge).

The screenshot tool starts with the visible part of the active browser page. In a split it captures one pane. Use [Full page](https://help.vivaldi.com/desktop/tools/capture-a-screenshot/) to scroll through a longer or wider document and return to your original position. This requires JavaScript and can trigger lazy loading. A moving layout may interrupt capture. **Stop** keeps the original screenshot. The full image is limited to 24 million pixels, 32,760 pixels along either side and 48 views.

Drag to crop. Use the arrow keys to move a selection, Shift with arrows to resize it, Ctrl for one-pixel steps and Ctrl+A to reset. Ctrl+C copies the result. Ctrl+S opens the PNG file chooser. Saved images and clipboard contents can outlive private tabs. The [Qt Quick capture](https://doc.qt.io/qt-6/qquickitem.html#grabToImage) can omit protected or separately composited media. Sticky headers and moving content may repeat. Only the outer document scrolls. Use Print for paginated output.

Select a short passage before pressing **Ctrl+F** to start with that phrase. Feria takes up to 256 characters of ordinary page text or a selection in a local PDF. It skips longer selections and editable fields. The search stays in the current document. Local PDF search ignores case.

Choose a default search engine in Settings. Under site search, give a site a keyword and an HTTPS address such as `https://example.org/search?q=%s`. Type `@example moon rocks` with a keyword of `example` and press Enter to send those words to the site. Suggestions come from local data.

You can also [start with a search box](https://help.vivaldi.com/desktop/tools/search/) in a regular tab. Right-click the field, choose **Add site search…**, check the address, give it a keyword and choose **Save shortcut**. The suggestion uses only the search field name and an HTTPS destination on the same host. The search terms, other form fields, old query and fragment stay out. For forms that need extra fields, edit the suggested address before saving.

Feria checks a field only when you open its menu. It supports [GET forms](https://www.chromium.org/tab-to-search/) in the main page when JavaScript is enabled. Private tabs, frames, password forms and POST forms are excluded. A page using HTTP must explicitly offer an HTTPS action on its own host. You can still add a shortcut manually in Settings.

Highlight a passage and right-click it to search with your default engine. **Search with** lets you [choose a different provider](https://help.vivaldi.com/desktop/tools/search/) for a single search, including a saved shortcut. **Search in split view** opens the default search next to the original tab in the main browser. Your selection goes to the chosen site, including in private browsing.

For [translation](https://support.google.com/chrome/answer/173424?hl=en), select up to 800 characters outside an editable field in a browser tab and choose **Translate selection…**. Choose a language, then review or edit the text. **Send to Google** opens [Google Translate](https://support.google.com/translate/answer/6142478?hl=en) in a private tab. That website receives the text in the address, without the source page’s URL. Cancel keeps the text on your device. This requires a connection and leaves the original page in its language.

Click the address or press **Ctrl+L** to edit it in place. When a matching hostname appears in lighter text, press Tab or Right to complete it. This fills only the host, leaving out paths and queries. Type `@` for a list of local searches and site shortcuts. Use the arrows and Enter to choose one, or type a few letters and press Tab. A site search only leaves the device when you submit your terms.

Under **Settings → Address suggestions**, choose whether open tabs, bookmarks and history appear while typing. You can always request a list explicitly with its `@` keyword. Private browsing never suggests regular history. These choices follow [Vivaldi’s address field options](https://help.vivaldi.com/desktop/navigation/address-field/).

Print preview shows the pages generated by Qt WebEngine. Change paper size, orientation, backgrounds, headers, footers or website margins and review the result. Save PDF writes the complete document from memory to your chosen file. In builds with Qt Print Support, choose Printer to look up installed devices. Select a printer before sending a job. Choose copies, color and a page range such as `1,3-5` there. The printer receives rasterized pages. The print service and printer can retain jobs, including jobs you submit from a private tab.

## Tabs, windows and reading in parallel

| Action | Keys or control |
| --- | --- |
| New regular or private session | Ctrl+T opens a tab in the current mode. Ctrl+Shift+N opens private browsing |
| New desktop window | Ctrl+N. Shift+click a link or right-click it and choose **Open link in new window** |
| Find a tab or group | Ctrl+Shift+A |
| Switch between top and left tabs | Ctrl+Alt+V on a browser tab |
| Save or reopen a group | Ctrl+Alt+G in regular browsing |
| Open, switch or rename a workspace | Ctrl+Alt+W in a regular browser tab |
| Switch tabs | Ctrl+Tab or Ctrl+Shift+Tab, Ctrl+1 through Ctrl+8, Ctrl+9 for the last tab |
| Move a tab | Drag it, or press Ctrl+Shift+Page Up or Page Down within its pinned or unpinned section |
| Select several tabs | Ctrl+click to add or remove one, Shift+click for a range. Escape clears the selection |
| Mute | Ctrl+M or the sound control in a tab |
| Control playback across tabs | Ctrl+Alt+M or the audio icon in the browser menu |
| Float a tab on top | Ctrl+Alt+P or right-click a tab and choose **Float tab on top** |
| Close or restore | Ctrl+W or Ctrl+F4, then Ctrl+Shift+T to reopen a recently closed regular page |
| Toggle a separate browser or site window fullscreen | F11 hides the system frame and keeps browser controls available. Use F11 or the exit button to return. Esc leaves a fullscreen player first |
| Close a separate browser window | Ctrl+Shift+W or the window’s close button |
| Quit Colosseum from the browser, a separate window or Developer Tools | Ctrl+Q |
| Compare two pages | Alt+Shift+N. Use Alt+Shift+Left or Right to choose the active pane |
| View tab activity | Shift+Esc |

Each [browser window](https://help.vivaldi.com/desktop/tabs/windows/) has its own tab strip. **Ctrl+T**, Ctrl+click, tab numbers, cycling, pinning, grouping and reordering stay in that window. Use **Return to Feria** to bring just the current tab back to the main app. A separate window can have regular tabs or private tabs. It shares the corresponding profile with the main app.

Right-click a web link and choose **Preview link** to open a compact window, inspired by [Peek in Arc](https://resources.arc.net/hc/en-us/articles/22513842649623-Arc-for-Windows-2023-2026-Release-Notes). The link loads as a real page in the same workspace and profile. Regular history and site data rules apply. A private link stays private.

Press **Escape** to close the preview or **Keep tab** to move the live page into the window you came from. If that window has closed, the page returns to the main browser. Opening another tab in the preview turns it into a tabbed window.

**Ctrl+Shift+W** closes all tabs in the separate window, including pinned tabs. Review prompts about unsaved work as they appear. Choosing **Stay** stops the remaining closes. If a popup in another window still needs its opener, close that popup first.

In a regular browser tab, **Ctrl+Shift+T** brings back the last eligible tab or [a window closed as a set](https://help.vivaldi.com/desktop/tabs/windows/). Open **Ctrl+Shift+A → Recently closed** to choose one page or the **Window** button beside a set of pages. A single tab reopens in your current window. A recovered window gets its own tab strip, with the original order, workspace, groups, pins and active tab where available.

This uses the same ten recent records for the account. Forgetting a page, clearing history or switching accounts removes it from that recovery list. The window option needs at least two eligible pages from the same close. It leaves out private browsing, form submissions and addresses that cannot be safely reloaded. Each address loads afresh. A failed page can be tried again.

Drag a loaded web tab away from the strip and release when the window hint appears. Press **Escape** during the drag to cancel. Hold a tab near either end of the strip to scroll while reordering. The page keeps its live state and its regular or private profile. Choose **Return** in the new window to bring it back. You can also use the tab menu to move it.

Drop a single HTTP or HTTPS link on the tab strip or its plus button to open it in the current workspace and browsing mode. Drop text or a link into the address field to review it before pressing Enter.

To [move a tab between windows](https://help.vivaldi.com/desktop/tabs/windows/), right-click it and choose the window by its current page title. Only browser windows in the same workspace and browsing mode are offered. The list skips site windows, dialogs, floating players and windows waiting on a prompt. A tab can also move straight from a separate window back to Feria, or you can drag it out to start another window.

You can also [drag a tab](https://support.google.com/chrome/answer/2391819?hl=en&co=GENIE.Platform%3DDesktop) onto the visible tab strip of another compatible window. Watch for **Release to move here** in the destination. The same gesture works back into Feria when its tab strip is visible. Press **Esc** to cancel. On platforms without window hit testing, use the tab menu.

**Workspaces** keep sets of live tabs together, as in [Vivaldi](https://help.vivaldi.com/desktop/tabs/workspaces/). Start in **Main**, then use the workspace control on the tab strip to create or switch sets. Use the arrow keys and Enter to return to the last selected page in a set. Right-click a regular browser tab and choose **Move to workspace** or use **Move to** after selecting several tabs. The active page follows a move. A split ends if its pages move apart.

Tab cycling, split view, grouped closes, the side panel and saving tabs together apply to the current workspace. Use **Ctrl+Shift+A** or type `@tabs` to find tabs across workspaces. **Merge into Main** moves all tabs back without closing them. Groups with the same name combine. Return any detached windows before renaming or merging.

All workspaces share the regular profile. Private browsing and provider spaces stay separate. Closing the last tab removes a named workspace from the picker. Eligible tabs keep their workspace when reopened or restored. Save a group when you want a snapshot you can return to after closing the tabs.

Pin, duplicate and group pages from the tab controls. Select the group counter to fold or expand a group. A split displays two live pages from the same profile. Drag the divider, swap the pages or stack them. Leaving the split keeps both tabs. You can also open a link beside the current page from its context menu.

Right-click a tab and choose **Select and organize tabs… → Group all by site** to collect tabs that share a host, similar to [Vivaldi’s tab stacks](https://help.vivaldi.com/desktop/tabs/tab-stacks/). This covers the current window, workspace and browsing mode. Feria skips pinned tabs, existing groups and tabs with no matching host.

For [multi-tab selection](https://help.vivaldi.com/desktop/tabs/tab-selection/), start with the active tab and Ctrl+click another tab. On a focused tab button, Ctrl+Space and Shift+Space work too. Click the selection count or right-click a selected tab to group, pin, mute loaded pages, bookmark or close the selection. Right-click a single tab and choose **Select and organize tabs** to select the same site, the same group or all tabs in the current strip. Private browsing stays separate.

Give a group a color when creating it. To recolor it, select the whole group. Ctrl+W closes selected unpinned tabs while the selection is active. If the last page closes, Feria keeps a new tab in the same browsing mode. Choosing to stay on a page with unsaved work stops the remaining closes. Pages already closed stay closed.

To keep tabs on the left, enable **Show tabs on the left** in Settings or press **Ctrl+Alt+V**. The layout preference and bookmarks bar apply to all tabbed windows. Each window moves its strip back to the top automatically when it is narrow or when the library needs the space. Your preference stays saved. Both layouts support pinning, folding groups and dragging to rearrange tabs.

Use the chevron above the tabs to [collapse the strip to icons](https://brave.com/blog/vertical-tabs/) in just this window. Hover over an icon or move keyboard focus to it to see the title. Middle-click a tab to close it, or use **Ctrl+W** for the current tab. Use the chevron again to bring back the labels.

Ungrouped regular browser tabs pinned across the top use [compact pins like Chrome](https://support.google.com/chrome/answer/2391819?co=GENIE.Platform%3DDesktop&hl=en). You’ll see a site icon or a letter. Hover for the full title. To keep the labels, disable **Use compact pins** in Settings.

Open **Ctrl+Shift+A** to filter by workspace, pins, audio or memory state. Choose **Recent first** to order results by last use. On a short screen, click **Tabs** to return to the full browser menu.

For [recent tab cycling](https://help.vivaldi.com/desktop/tabs/tab-features/), open **Settings → Tabs and bookmarks** and turn on **Cycle through tabs in order of recent use**. Hold Ctrl and tap Tab to highlight the last tab you used in this window. Keep tapping Tab to move through the list or add Shift to reverse direction. Release Ctrl to switch or press Escape to cancel. The list stays within this workspace and browsing mode. Ctrl+Page Up and Ctrl+Page Down always follow strip order.

**Find duplicates** groups exact address matches in this workspace, inspired by [Vivaldi’s Windows Panel](https://help.vivaldi.com/desktop/tabs/window-panel/). Review the extra copies, check the ones to close or choose **Select extras**, then confirm with **Close**. Pages can share an address and have different edits. The current tab, pinned pages and a representative of each set are protected. If a surviving copy navigates away while another page asks about unsaved work, Feria rechecks the matches before going on.

Hover over a tab to see the title, site, activity and, on Windows, the renderer’s working memory. This number can include other pages in the same process. Like [Chrome’s tab hover cards](https://support.google.com/chrome/answer/12929150?hl=en), **Settings** lets you hide the memory figure.

**Show page images** is off by default. Enable it to keep up to 12 small previews in memory from regular tabs you’ve viewed. The images can contain personal information. Feria skips private pages, recognized sign-in links and pages where it detects password fields or embedded frames. It drops previews when you disable the feature or enter private browsing. Hovering never wakes an unloaded page.

Right-click a tab to open a neighbor or to close duplicates, other tabs or tabs to its right. The menu shows the number of tabs affected. If a site asks about unsaved work, choosing to stay stops the remaining closes. In the tab list, **Recently closed** lets you reopen a specific regular page or forget it.

Save the regular browser tabs in your workspace or a named group together. A saved group remembers addresses, titles and order. It stays available after you close the tabs. Opening a group loads the selected page first and waits until you select the others. You can also open a bookmark folder as a group. Private pages, provider spaces and sign-in links are excluded from snapshots.

In **Ctrl+Alt+G → Edit**, use **Up**, **Down** and **Remove** to change the saved pages, then **Save changes**. Open tabs stay as they are. If this group opens at startup, the first saved page opens first. **Cancel** discards the edits. To replace the whole list, choose a set of open tabs and use **Replace**.

The activity view reports renderer CPU and memory on Windows. Several pages can share a renderer. Adding all rows can count the same process more than once. **Freeze** pauses background work and keeps the page in memory. Switching back wakes it. Use site information to keep a particular site active.

**Unload** frees memory by discarding the document. The tab keeps its address and reloads when you select it. Settings can unload eligible tabs after they have been frozen for a chosen time. The default is **Never**. Feria consults the engine and checks for signs of edits and media in progress. Sites can keep unsaved work in other ways. Pin important tabs or choose **Keep active** to protect them.

In **Settings → Performance**, enable **Keep pages in memory for faster Back and Forward** to use the [Qt WebEngine back/forward cache](https://doc.qt.io/qt-6/qml-qtwebengine-webenginesettings.html#backForwardCacheEnabled-prop) for regular browser tabs. It starts off. [Eligible pages can return with their live state](https://web.dev/articles/bfcache), including edits. The engine can evict a page at any time. For instance, [a cookie change can cause a page marked no-store to reload](https://developer.chrome.com/docs/web-platform/bfcache-ccns). This uses more memory and a restored page can show old information. Press F5 for a fresh copy. Close the tab to discard its in-memory pages.

Media controls show one audio or video player per live tab in your current browsing mode. Pause, play, change the volume, mute, loop, seek, change speed or switch to the source tab. If a live stream allows seeking, move back within its available range and choose **Live** to catch up. Some sites handle playback inside embedded frames or custom controls. Use their own controls if a player is missing or a command is declined.

For [Mute other tabs](https://help.opera.com/en/latest/browser-window/), right-click a tab or choose **Mute others** next to a player. Other tabs and service spaces in that browsing mode go quiet, including new ones. The selected page keeps its existing sound settings. **Ctrl+M** can unmute one other tab for its current site. Use **Undo** in Media controls or **Undo mute other tabs** from a tab menu to restore the previous sound settings. Closing the chosen tab also removes the temporary mute. Regular and private browsing stay separate.

The focused Feria window accepts [media keys](https://doc.qt.io/qt-6/qt.html#Key-enum) for Play, Pause, Play/Pause and Stop. Rewind and Fast Forward seek ten seconds in a seekable recording. Stop pauses and returns to the earliest seekable position. These commands apply to a player in the current document, including a floating video. The operating system can route some keys elsewhere. To reach a player in another tab, use **Ctrl+Alt+M**.

On a video, check the resolution and [dropped frames](https://developer.mozilla.org/en-US/docs/Web/API/HTMLVideoElement/getVideoPlaybackQuality). Choose a language where the player offers standard [captions or subtitles](https://developer.mozilla.org/en-US/docs/Web/API/TextTrack/mode). Choose **Captions off** to turn them off. Feria leaves chapters and metadata tracks alone. Custom subtitles drawn by a site can still have their own settings.

Open a loaded web page and choose **Formats** in Media controls to check this installation. The two columns report the engine’s estimates for [direct playback](https://developer.mozilla.org/en-US/docs/Web/API/HTMLMediaElement/canPlayType) and [Media Source streaming](https://developer.mozilla.org/en-US/docs/Web/API/MediaSource/isTypeSupported). The check uses example codec profiles and sends no files or test requests. Other profiles, audio combinations, [Qt codec options](https://doc.qt.io/qt-6/qtwebengine-features.html#html5-video-and-audio) and service restrictions can affect playback.

Floating moves the existing page into a compact window that stays on top. If a player supports fullscreen, use its fullscreen button to fill the window. Press Escape to leave the player's fullscreen view, then choose **Return** or press **Ctrl+Alt+P** to put the tab back in Feria. This keeps the page, its controls and its sign-in together.

For a [pop-out video](https://help.vivaldi.com/desktop/media/pop-out-video/) view, open Media controls with **Ctrl+Alt+M** and choose **Float video**. On a page with several players, right-click the one you want and choose **Float this video**. Feria frames the player in its original tab. Press **Space** or click the video to pause and resume. Use the volume buttons or drag the timeline. The arrow keys seek ten seconds back or forward where available. Choose **Page** or press **Escape** to see the whole tab. Choose **Return** to reattach it.

The video must fit in the visible page. If a site changes the player, covers it or scrolls it off screen, the window can return to the whole tab. The feature skips embedded frames, live camera streams, [encrypted media](https://developer.mozilla.org/en-US/docs/Web/API/HTMLMediaElement/mediaKeys) and players that [disable picture-in-picture](https://developer.mozilla.org/en-US/docs/Web/API/HTMLVideoElement/disablePictureInPicture).

## Site windows

Press **Ctrl+D** on a regular browser page, select **Open shortcut in its own window** and save. Open the shortcut from a new tab or choose **Window** in Bookmarks. Launching it again in that workspace brings back the existing window. Middle-click the new-tab shortcut for a regular background tab.

The compact bar shows the origin. Click it or use Ctrl+L for the full address. Navigating to another origin or a detected sign-in page restores the regular toolbar. Alt+Home returns to the window’s start page. Choose **Open in tab** to bring that same live page back into Feria.

To change where the window opens, use the arrow next to Home or press Alt+Shift+Home. Choose the current page or the original bookmark, review the address, then select **Open** for one visit or **Use as start** to remember it for Alt+Home and future launches. Choosing the original bookmark as the start resets the preference. Changing the bookmark’s address or disabling its window also resets it.

Some [web apps](https://support.google.com/chrome/answer/9658361?co=GENIE.Platform%3DDesktop&hl=en) publish a [start page](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Manifest/Reference/start_url) and [shortcuts](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Manifest/Reference/shortcuts) such as Inbox. Choose **Check site** to look for them. Feria requests a public JSON manifest from the same origin without sending cookies or a referrer. It skips redirects, files over 64 KiB and links outside that origin or [app scope](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Manifest/Reference/scope). You can review up to eight additional destinations. Feria saves only the start address you choose.

In a site window or a detached browser tab, use **Menu** or Alt+F to open the library. Ctrl+D bookmarks the page in that window. F9 opens its reader, Ctrl+Alt+S shares its address and Ctrl+Shift+S captures it. Ctrl+U and F12 target that page even when a different tab is selected in the app. Ctrl+J opens the downloads for that profile. Shift+Esc and Ctrl+Alt+M list tasks and media in the same browsing mode.

Bookmarks and settings belong to the account. A bookmark saved by hand in a private window stays after you close the window. The compact floating player and site dialogs have fewer controls. Return to a regular tab for split view or duplicate review.

Right-click the shortcut to edit it. Clearing the window option leaves the bookmark and shortcut. Removing the shortcut also turns off the window option. Like [Edge’s website windows](https://support.microsoft.com/en-us/edge/apps-and-widgets-that-depend-on-microsoft-edge), this gives a site its own window. Feria keeps the shortcut inside Colosseum and uses the regular profile. It does not register an app with the operating system, grant extra permissions or guarantee offline use. Use HTTPS or a loopback address.

## Saved pages and downloads

Use **Open offline** in Downloads to read a saved web page, or open the document with Ctrl+O. For images and styles, prefer a single web archive (MHTML). Separate HTML resource folders stay outside the viewer. Only open files from a source you trust.

Offline view accepts web archives, HTML, plain text, common images and PDFs up to 64 MB. It leaves the active tab in place and keeps local paths out of web history and session restore. Each non-PDF document uses a separate temporary profile. [WebEngine settings](https://doc.qt.io/qt-6/qml-qtwebengine-webenginesettings.html) and a [request interceptor](https://doc.qt.io/qt-6/qwebengineurlrequestinterceptor.html) restrict scripts, links and external resources. Embedded media and scripts may be unavailable. Saving a file can leave a download record or an operating system trace.

Use **Ctrl+F**, **F3**, zoom and **Ctrl+W** in offline view. To read a PDF, use the arrows, Page Up, Page Down, Home, End or enter a page number. Fit the page or its width and rotate it as needed.

- Click the book or press **Ctrl+Alt+O** to browse the PDF’s [outline](https://doc.qt.io/qt-6/qpdfbookmarkmodel.html). Type a heading, use the arrows and press Enter. **Alt+Left** and **Alt+Right** revisit locations while the file is open.
- Drag over text or press **Ctrl+A** for the current page, then **Ctrl+C** to copy. Escape clears the selection. Clipboard contents can outlast a private session.
- [Internal links](https://doc.qt.io/qt-6/qpdflinkmodel.html) jump inside the document. Check a web address before choosing **Open tab** or **Open private tab**. Feria loads that site in a background tab in the same browsing mode and keeps the document offline. Escape cancels.

If a PDF asks for a password, enter it in the offline viewer. [Qt PDF](https://doc.qt.io/qt-6/qpdfdocument.html#password-prop) opens the file on this computer. Feria clears the field after each attempt and asks again when you reopen the file. You can search and follow the outline. Selection and copying are unavailable for PDFs that require a password.

The local viewer uses [Qt PDF](https://doc.qt.io/qt-6/qpdfpagerenderer.html) for rendering, [selection](https://doc.qt.io/qt-6/qpdfselection.html) and [text search](https://doc.qt.io/qt-6/qpdfsearchmodel.html). It needs a text layer for scans. It handles up to 4,096 outline entries and 512 link areas per page. Form editing and annotations from [Chrome's PDF viewer](https://support.google.com/chrome/answer/16215622?hl=en) are unavailable.

- **Ctrl+D** saves the current page. Set a folder, choose **Read later** or select **Add to new tabs** for a shortcut. **Ctrl+Shift+D** saves regular tabs to a folder. **Ctrl+Shift+O** opens bookmarks and **Ctrl+Shift+B** toggles the bookmarks bar.
- **Manage** in Bookmarks imports or exports a browser bookmarks HTML file. Import only a file you choose. No other browser profile is read.
- **Ctrl+H** searches local visits. Use the date filters or a site name to narrow the list, then remove individual visits or a selection.
- Switch on **By site** to see matches grouped by host and port, most recent first. In regular browsing, **Open in tab group** brings back the matching pages for that site. You can also select 2–50 visits across sites and open them as a group. The first page opens immediately. The others wait until selected. This uses your local history and the current workspace, inspired by [Chrome’s history groups](https://support.google.com/chrome/answer/95589?hl=en&co=GENIE.Platform%3DDesktop).
- **Ctrl+J** opens downloads. Filter by file kind or search a filename or host. [Pause, resume or cancel](https://support.google.com/chrome/answer/95759?hl=en&co=GENIE.Platform%3DDesktop) when the engine permits it. Removing an entry leaves the file on disk.
- In Settings, choose a writable local download folder. On Windows you can ask where to save each download. Open supported media, books, images, text and PDF files explicitly. Use **Open folder** for other file types.
- If two pages suggest the same name, automatic downloads use a numbered alternative. Feria checks existing files plus active transfers in both regular and private browsing before accepting each download. With **Save As**, choose another name if a transfer is already using the path.

For [automatic downloads](https://support.google.com/chrome/answer/95759?hl=en&co=GENIE.Platform%3DDesktop), Feria allows one file in a new tab. Opening an address, clicking, tapping or pressing Enter or Space on the page allows one more. Download commands in the page menu also work. A website cannot grant itself another download by simulating a click.

If a site needs to send several files together, open **Site information → Allow multiple automatic downloads** and ask the site to start again. Only grant this to a site you trust. Private choices end with that private session. [Qt needs a decision when the request arrives](https://doc.qt.io/qt-6/qml-qtwebengine-webenginedownloadrequest.html), so Feria declines extra files immediately and never replays the request for you.

Feria [warns about file types](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-security-downloads-interruptions) that can run software or change the device. This includes many installers, scripts, shortcuts, disk images and macro documents. It checks the suggested name and reported file type. It does not scan the contents or check the site's reputation. A misleading or invalid filename can block a download entirely.

On Windows, read the warning in **Review download** before choosing **Save anyway**, even if you have a default folder. On other desktops, **Allow once** gives you one minute to click the same download again in the same tab. Leaving the tab cancels that approval. Links that change with every click may need another review. A site’s multiple-download permission cannot approve these files.

Downloads from a separate window appear in that window. You can close a regular tab during a transfer and follow its progress in **Downloads**. Closing the last private tab ends pending private transfers. An interrupted download offers **Resume** only while the engine [still considers it resumable](https://doc.qt.io/qt-6/qml-qtwebengine-webenginedownloadrequest.html#isFinished-prop).

Feria estimates transfer speed while the list is open. The remaining time is approximate and requires a known file size. When several transfers match your filters, **Pause all** and **Resume all** affect just those matches in this profile. Review interruptions individually.

### Organizing bookmarks

To keep a passage with its source, select up to 4,000 characters on a regular web page and right-click **Save to bookmark note**. Review the text and choose **Save** or press **Ctrl+Enter**. If that page already has a note, the selection goes at the end. **Cancel** discards the draft. This follows [Vivaldi’s selection and append actions](https://help.vivaldi.com/desktop/tools/notes-manager/) with one plain-text note per bookmark.

Use **Ctrl+D → Add note** for your own words. Choose **Edit note** to change or clear it. **Ctrl+Shift+O** searches notes alongside bookmark titles, addresses and folders. Notes stay in this account’s bookmarks on this device. They do not appear in the address suggestions, private browser or exported bookmark HTML.

Use **Ctrl+Shift+O** and the sort menu to browse in bar order, by date saved, alphabetically or by last visit. Sort and search only affect this view. Last visited uses the regular visits still in your history. In the reading list, the default order puts unread pages first.

1. Search or open a folder, then choose **Select**. Click individual pages, Shift-click a range or press **Ctrl+A** to select the visible results.
2. Choose an action. Move the selection to a folder, to the top or bottom of the bar, or into or out of the reading list. **Delete bookmarks** asks you to confirm the count.
3. For a folder move, choose an existing destination, type a new path such as `Travel/Paris` or choose **No folder**.

Drag a bookmark on the bar or a shortcut on a new tab to change its position. Both use the same bookmark order. **Undo** in Bookmarks restores the last batch change or drag until another bookmark change, profile switch or restart. This follows [Chrome bookmark management](https://support.google.com/chrome/answer/188842?hl=en-GB).

## Profiles and site controls

### Sharing a screen or window

In a regular tab on an HTTPS site, open **Site information → Screen or window sharing → Let page ask once**. Start presenting in the page within two minutes. The blue bar shows when the page can ask. Use **Cancel** to withdraw the invitation. Feria also allows the loopback addresses used for local development. Service views and private tabs keep screen access off.

1. Select a window or an entire screen from the [sources that Qt reports](https://doc.qt.io/qt-6/qwebenginedesktopmediarequest.html). An entire screen can include notifications and other windows. The list can change while you choose. Verify the selected name and choose **Continue**.
2. Check the requesting site, the source name and whether the site requested audio. Choose **Share window** or **Share screen** to grant access. Escape cancels. A request from a different origin is refused. Availability and actual audio support depend on your platform.
3. End the presentation in the page or **Close tab**. If the page asks about unsaved work, confirm leaving to close it. **Screen access allowed** records the [permission decision](https://doc.qt.io/qt-6/qwebenginepermission.html). Qt does not tell Feria when a page stops streaming. The notice stays until the document is replaced or closed. Use **Show tab** to return from another tab.

For another presentation, reload the page or use a new tab and [grant access again](https://developer.mozilla.org/en-US/docs/Web/API/MediaDevices/getDisplayMedia#security). Reloading can end a call or discard unsaved changes.

### Working on local files

On compatible sites, an editor can use [File System Access](https://developer.chrome.com/docs/capabilities/web-apis/file-system-access) to open or save a file you choose. Check the site name in the picker. Selecting a file can give the site access to its contents.

When [Qt asks for additional access](https://doc.qt.io/qt-6/qwebenginefilesystemaccessrequest.html), Feria shows the site, the full path and whether it wants to read or edit. Folder access includes subfolders. Choose **Cancel** or press Escape to refuse. Changing pages cancels a pending choice. **Allow edits** can change files on disk even in private browsing.

Chromium manages the lifetime of a file handle. It may block a protected folder or reuse permission for an open editor. Feria does not maintain its own list of approved files.

### Browsing preferences

**Settings** opens with a local search field and a category picker. Search for words like `memory saver`, `third party cookies` or `sound`. Press Enter or Down to focus a matching control. **Show all** restores the complete list. As in [Vivaldi’s settings search](https://help.vivaldi.com/desktop/appearance-customization/settings/), the field helps locate a preference. Feria searches control names and keywords and leaves your saved addresses and file paths out of the search.

Regular browsing data belongs to the selected Colosseum account. Previous tabs are offered for restoration. Restoring a tab loads its address again. A form submission, unsent edit or signed link may be unavailable.

Under **Settings → Home and startup**, choose [Continue where I left off](https://support.google.com/chrome/answer/95314?co=GENIE.Platform%3DDesktop&hl=en). Selecting **Feria** resumes an open regular tab in the main window or restores eligible pages from the last session. **Ctrl+T** still opens a fresh tab.

Feria remembers which regular tabs were together, the selected tab in each window, workspaces, pins and groups. It can reopen up to eight separate tabbed windows and fits their saved positions to the current screen. Extra pages stay in the main browser. Only the [selected pages load at first](https://help.vivaldi.com/desktop/appearance-customization/starting-vivaldi/). The other tabs wait until you select them.

When the recovery list reaches 50 pages, Feria keeps the newest eligible pages and drops older entries to make room. Dismissing an offer removes it from recovery.

Private windows, service spaces, compact site windows, link previews, floating players and web dialogs stay out of automatic window recovery. The manual **Restore previous tabs** action keeps restored pages together in Feria.

If [Qt cannot open the profile](https://doc.qt.io/qt-6/qml-qtwebengine-webengineprofileprototype.html), Feria leaves the tab unloaded. After the profile becomes available, choose **Try again** or press **F5** to open the same address. You can also close the tab with **Ctrl+W**.

If a page [crashes](https://support.google.com/chrome/answer/95669?hl=en), Feria keeps the tab open. Choose **Reload** or press F5 to try again, or **Close** to leave the tab. Unsaved page changes can be lost. If the next request fails, the site or Chromium can display its own error and recovery instructions.

Private tabs use a shared temporary profile until the last private page and its outstanding work retire. They stay out of regular history, session restoration and the closed-tab list. Bookmarks you explicitly save and files you download can remain. Private browsing does not hide network traffic.

Choose **Site information → Sound** to mute or allow sound from an origin across its tabs. You can also right-click a tab and choose **Mute site**. Set the default under **Settings → Mute sites by default**. Private tabs share their own exceptions. [Muting in Qt WebEngine](https://doc.qt.io/qt-6/qml-qtwebengine-webengineview.html#audioMuted-prop) leaves playback running. Ctrl+M mutes one tab as you browse, or lets you hear a muted site in that tab until you switch origins or change the sound rule.

Hover over a link in a browser tab to see the destination in that pane. Feria uses [the link supplied by Qt](https://doc.qt.io/qt-6/qml-qtwebengine-webengineview.html#linkHovered-signal) without fetching the page. The preview shows the encoded address. It leaves out credentials and shortens recognized sign-in links to the origin. A website can still send you elsewhere when you click.

The warning triangle beside an HTTP address indicates an unencrypted connection. For HTTPS, the information icon identifies the site controls. Check the host before entering information. The panel includes the [response type and status](https://doc.qt.io/qt-6/qml-qtwebengine-webengineloadinginfo.html) when the engine supplies them.

When the address bar is narrow, Feria [keeps the hostname in view](https://chromium.googlesource.com/chromium/src/+/main/docs/security/url_display_guidelines/url_display_guidelines.md) before the path. It can split the host at a dot. When the whole host and port cannot fit, choose **Show URL**. The resting address and its tooltip use the same sign-in link protection as the hover preview. Click or press **Ctrl+L** to edit the full address.

Use **Settings → Website defaults** to control JavaScript, images, autoplay, popups, dark colors, WebRTC interfaces, canvas access and PDF handling. Find **Stop animated images** separately in Settings. These [browser defaults and site exceptions](https://support.google.com/chrome/answer/114662?hl=en&co=GENIE.Platform%3DDesktop) apply to regular and private browsing. Reload open pages after a change. Blocking scripts or popups can prevent sign-in or playback.

Open **Site information** to see which options apply to this site. Change a checkbox to make an exception. The reset arrow beside it restores the default for that one option. Regular and private tabs keep separate exceptions. **Site settings and permissions** lists saved choices and supports searches such as `images allowed`.

The panel also controls site permissions, saved zoom and idle freezing. Website notifications are blocked.

When a site asks for location, clipboard or installed font access, **Allow now** or **Not now** answers the current request. Qt can answer simultaneous requests for the same permission from the same origin across tabs and windows in that profile. Feria [resets the choice to Ask](https://doc.qt.io/qt-6/qwebenginepermission.html#reset) immediately afterward. This does not undo access or recall data already shared.

To save a choice, select **Remember for this site**, then **Allow** or **Block**. Escape dismisses the request without saving a choice. In a private window the option reads **Remember during this private session**. The decision stays in the [private profile](https://doc.qt.io/qt-6/qml-qtwebengine-webengineprofile.html#persistentPermissionsPolicy-prop).

Search Settings for **spelling** and choose **English (US)**. Right-click an underlined word in a web form for local suggestions. The feature starts off. Pages can disable checking for individual fields. Supported desktop builds [convert a dictionary with Qt](https://doc.qt.io/qt-6.5/qt-add-webengine-dictionary.html) using the [English SCOWL data](../native/third_party/scowl-en/README.md). The list of languages depends on the dictionaries available to the engine.

In Settings, **Site settings and permissions** lets you revisit previous choices. You can separately block third-party cookies and selected advertising or analytics hosts. Host protection starts on for a fresh profile (previous explicit choices are preserved). A bundled HaGeZi Multi LIGHT wildcard-domain snapshot covers advertising, analytics, trackers, telemetry and some badware offline. Add more hostnames or use exceptions from the page’s site information. Embedded services and sign-in can break when blocking is on.

With host blocking on, choose **Import list** under **Privacy and security**. Review the domain count, skipped entries and examples, then choose **Use list** or **Cancel**. Feria keeps one imported list for the current account. It checks that list in regular and private tabs. Replacing or removing it leaves the original file and the manually entered domains alone. Reload open pages after a change.

Like [Vivaldi’s local list option](https://help.vivaldi.com/desktop/privacy/tracking-and-ad-blocking/), this works with a file on your computer. Feria accepts UTF-8 text up to 4 MiB and 100,000 unique domains. Use one plain domain per line or [HOSTS entries](https://man7.org/linux/man-pages/man5/hosts.5.html) mapped to `0.0.0.0`, `127.0.0.1`, `::` or `::1`. A domain covers its subdomains on other sites. URLs, wildcards, exception rules and page selectors are skipped. Use a domain-only list to avoid losing exceptions. Feria never fetches updates while browsing. The bundled snapshot is refreshed during release preparation; imported lists remain independently managed. See [list provenance and maintenance](../native/feria/tracker-baseline/README.md).

With host blocking on, open **Site information → Blocked requests here → Details** to check which rules matched, similar to the [site controls in Brave](https://support.brave.app/hc/en-us/articles/360022806212-How-do-I-use-Shields-while-browsing). The counts cover [requests Qt associates with this origin](https://doc.qt.io/qt-6/qwebengineurlrequestinfo.html#firstPartyUrl) across tabs in this profile. The panel shows matching rule names. A single rule can cover many subdomains and a website can repeat the same request.

Feria keeps counts in memory for up to 64 recently affected origins per profile. It skips request paths, query strings and individual third-party addresses. Removing regular browsing history or clearing site settings resets the regular profile’s site counts. Changing the list or turning off blocking resets site counts in both profiles. The single total under **Site settings and permissions** continues until the profile closes.

If a page needs a domain blocked by the bundled or imported list, select **Allow on this site** beside the matching rule. That exception covers the domain and its subdomains for this site only. Other rules still apply. Use **Block again** to remove the exception. Regular and private tabs keep separate exceptions.

Under **Privacy and security**, choose whether to block [third-party cookies](https://support.google.com/chrome/answer/95647?hl=en&co=GENIE.Platform%3DDesktop). If a sign-in form or embedded player stops working, open **Site information** on the page containing it. Change **Block third-party cookies and cross-site storage** there, then reload. The exception applies to [the top-level origin Qt reports](https://doc.qt.io/qt-6/qwebenginecookiestore-filterrequest.html#firstPartyUrl-var). It can also affect [other embedded storage](https://doc.qt.io/qt-6/qwebenginecookiestore.html#setCookieFilter). The site can still impose its own restrictions.

The reset arrow returns a site to the browser default. Private tabs share their own temporary exceptions. Changing the rule leaves existing cookies in place.

Choose **Site information → Review site cookies** to see counts for the current host in the current regular or private profile. Remove host cookies or explicitly include cookies shared with related hosts. Cookies can apply across ports and schemes. The panel waits for [removal events](https://doc.qt.io/qt-6/qwebenginecookiestore.html) before confirming removals. Sites can set new cookies as you browse.

To find cookies for a site you closed, go to **Settings → Site settings and permissions → Cookies** and search for the domain. Check whether the row covers only this host or also its subdomains before choosing **Remove**. If the set of cookies changes, review it again. A warning stays visible when earlier cookies could be missing, even after a successful removal.

Qt 6.11.1 [doesn’t replay a complete list of previously loaded cookies](https://github.com/qt/qtwebengine/blob/v6.11.1/src/core/net/cookie_monster_delegate_qt.cpp). When a regular Feria profile starts, the browser reads cookie identifiers, paths, domains and security flags from its own store in read-only mode. It skips cookie values. If this information is unavailable, the panel says so. Partitioned cookies may be missing or impossible to target individually. Deleting cookies leaves other storage in place.

Choose **Site information → Site storage** on a loaded page with JavaScript enabled. Review saved entries, this tab’s session entries, [IndexedDB databases](https://developer.mozilla.org/en-US/docs/Web/API/IDBFactory/databases), [offline caches](https://developer.mozilla.org/en-US/docs/Web/API/CacheStorage/delete) and [service worker registrations](https://developer.mozilla.org/en-US/docs/Web/API/ServiceWorkerRegistration/unregister). The panel uses the page’s exact origin, including scheme and port. It shows counts and an [estimate of storage usage](https://developer.mozilla.org/en-US/docs/Web/API/StorageManager/estimate). The estimate can include data outside these categories.

Check the categories you intend to remove and confirm. Removing offline work can be permanent. Other tabs may continue to use a service worker or [block a database deletion](https://developer.mozilla.org/en-US/docs/Web/API/IDBFactory/deleteDatabase). The request can finish when those tabs close. A site can also recreate its data. Use **Check again** to see what remains. Changing pages cancels an unconfirmed choice.

**Require HTTPS for new page visits** applies to new top-level requests. Feria tries HTTPS for ordinary HTTP links, blocks insecure form submissions and redirects, and leaves localhost and literal loopback addresses available. It never silently falls back to an insecure page. Existing documents, embedded resources and separate downloads have their own browser policies. The site settings list shows upgrade attempts and blocked page requests since this profile opened. These totals include unsuccessful attempts.

To change how you move around a page, enable arrow-key navigation or stop animated images under **Browser and appearance**. Use **Languages** to give sites a preferred order, such as `te-IN, hi, en-US`. This changes the [language preference sent with requests](https://doc.qt.io/qt-6/qml-qtwebengine-webengineprofile.html#httpAcceptLanguage-prop). Each site decides what to display. The per-site canvas option limits [pixel readback](https://doc.qt.io/qt-6/qml-qtwebengine-webenginesettings.html#readingFromCanvasEnabled-prop) and can affect image editors.

For [mouse gestures](https://help.opera.com/en/latest/shortcuts/), turn on **Use right-button mouse gestures** in **Settings → Page and sound**. Hold the right button over the main page of a web tab. Drag left to go back, right to go forward, down for a new tab or up then down to reload. Watch the action in the link strip, then release. Press Escape while dragging to cancel. A normal right-click still opens the menu.

Gestures stay within the same window and browsing mode. They pause while the page loads, during fullscreen video and in the second pane of a split. Reload gestures skip pages reached by submitting a form. Websites that handle right-clicks may also show their own controls.

**Ctrl+Shift+Delete** clears selected classes of regular browsing data. Choose a period for visits and download receipts. All-time options include site settings, permissions, HTTP cache and cookies. Cookie deletion can sign you out. Qt queues that operation, and the dialog distinguishes a request from a confirmed cache completion.

## Scope and references

The tab layouts also draw on [Edge vertical tabs](https://www.microsoft.com/en-us/edge/features/vertical-tabs). Tab icons come from the [live WebEngine view](https://doc.qt.io/qt-6/qml-qtwebengine-webengineview.html#icon-prop). Feria skips private tab icons and makes no separate request for sites in your history.

Feria keeps native controls and the engine supplied by Colosseum. Chrome account sync, password vault migration, the Chrome Web Store, proprietary codecs and premium-streaming certification are outside this guide. A successful local browser test cannot establish compatibility with a particular streaming service, identity provider, printer or hardware security key.

The desktop conventions draw on [Chrome keyboard shortcuts](https://support.google.com/chrome/answer/157179?hl=en), [tab management](https://support.google.com/chrome/answer/2391819?hl=en&co=GENIE.Platform%3DDesktop), [split view](https://support.google.com/chrome/answer/16971124?hl=en), [reading mode](https://support.google.com/chrome/answer/14218344?hl=en-GB), [site search](https://support.google.com/chrome/answer/95426?hl=en), [media controls](https://support.google.com/chrome/answer/9692215?hl=en) and [site permissions](https://support.google.com/chrome/answer/114662?hl=en).

The implementation uses [Qt WebEngine views](https://doc.qt.io/qt-6/qml-qtwebengine-webengineview.html), [profiles](https://doc.qt.io/qt-6/qml-qtwebengine-webengineprofile.html), [download requests](https://doc.qt.io/qt-6/qml-qtwebengine-webenginedownloadrequest.html), [cookie storage](https://doc.qt.io/qt-6/qwebenginecookiestore.html), [PDF rendering](https://doc.qt.io/qt-6/qpdfdocument.html) and [printer support](https://doc.qt.io/qt-6/qprinter.html).
