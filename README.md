<div align="center">

<img src="docs/icon.png" alt="" width="112">

# DweckPaste

**Copy from Claude. Paste into Word. Keep your bullets.**

DweckPaste is a free Mac menu bar app that fixes formatting as you paste, and remembers everything you copy.

<a href="https://dweckpaste.app/film/"><img src="docs/film.gif" alt="A list copied from Claude turns into dashes and asterisks, then DweckPaste turns it back into real bullets in Word" width="100%"></a>

**[Watch the film](https://dweckpaste.app/film/)** (1 minute, with sound)

### [Download for Mac](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)

macOS 14 or later, Apple silicon or Intel. It updates itself from the menu. [How to install](#install)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/cards-dark.png">
  <img src="docs/cards.png" alt="DweckPaste's history as a row of cards: a pinned note, a snippet named Email sign-off, a hidden password, a list copied from Claude, and a link with its title and picture" width="100%">
</picture>

</div>

## Lists that stay lists

Text copied from an AI chat or a web page often lands in a document as stray dashes and asterisks. DweckPaste notices which app you've switched to and gets your copy ready for it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/word-dark.png">
  <img src="docs/word.png" alt="On the left, copied text with Markdown dashes and asterisks. On the right, the same text with a heading, real bullets, numbering, bold and italics" width="100%">
</picture>

- **In Word**, you get real Word lists and headings that use your document's own styles.
- **In Outlook, Mail, PowerPoint, Teams, Slack, Notes, Pages and TextEdit**, you get rich text.
- **In every other app**, your copy keeps its original format unless you add a rule. Text clean-ups still apply.

Tracking codes come out of links and invisible characters go, too. Nested lists, tables, links, quotes and code all come across.

## Your history, still under ⌘V

A quick ⌘V pastes the way it always has. Keep ⌘ held and your recent copies appear. Tap V to go further back, and let go to paste.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/list-dark.png">
  <img src="docs/list.png" alt="The simple list of recent copies with a snippet at the top, and the same list being searched" width="100%">
</picture>

Press **⇧⌘V** to see the same history as cards, like the picture at the top of this page.

- **Search everything.** Start typing. Pictures are found by the words in them, so a screenshot turns up when you type something it says.
- **Edit before you paste.** Press **⌘E** to fix a typo or cut a line first.
- **Keep what you reuse.** Give a copy a name and it becomes a snippet that stays at the front: an email sign-off, your address, the reply you send every week.

## Several copies at once

Pick several pictures, files and text cards and paste them together in the order you picked them. Or copy several things in a row and paste them one at a time with ⌘V.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/several-dark.png">
  <img src="docs/several.png" alt="Two cards picked and numbered 1 and 2, with the choices to paste them together or one at a time" width="100%">
</picture>

## Private by design

- **No account, no tracking, no cloud.** Your history stays on your Mac.
- **Careful with passwords.** By default, DweckPaste hides recognized passwords and keeps them in memory until it sends a paste or five minutes pass. See **Passwords and privacy** below for exceptions.
- **Nearly offline.** Only link previews, photos in text copied from web pages, and the daily check for a new version use the internet, and you can turn them all off. The words in your pictures are read on your Mac, by macOS itself.
- **You choose what is kept.** Ignore any app, or pause the history by Option-clicking the menu bar icon.

The history file isn't encrypted. Other accounts on your Mac can't open it, but apps running under yours could.

## Install

1. **[Download DweckPaste](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)** and open the file.
2. Drag DweckPaste onto Applications, then open it from there.
3. macOS asks if you're sure, because it came from the internet. Click **Open**.
4. To let DweckPaste paste for you, turn it on in **System Settings > Privacy & Security > Accessibility**. The ⌘V list needs this.

Look for the clipboard icon at the top of your screen.

## How to use it

<details>
<summary><b>The ⌘V list</b></summary>
<br>

| While holding ⌘ | |
|---|---|
| Tap **V** | Go to an older copy |
| Let go | Paste it |
| Press **Space** | Preview the whole item, such as a photo. **←** and **→** flip through a stack of photos |
| Tap **F** | Search, then let go and type |
| Press **Esc** | Close without pasting |

Your history has no size limit unless you set one, and you can change both shortcuts.

While you hold the keys with the list open, macOS’s own shortcuts such as ⌘Space and ⌘Tab wait, so Space doesn’t open Spotlight.
</details>

<details>
<summary><b>The cards</b></summary>
<br>

Press **⇧⌘V** to open them. They show text, links with their title and picture, colors, pictures and files.

| In the cards | |
|---|---|
| **Return** | Paste |
| **⇧Return** | Paste as plain text. On a picture, paste the words in it |
| **⌥Return** | Copy without pasting |
| **⌘1** to **⌘9** | Paste by number |
| **Space** | Preview |
| **⌥P** | Pin to the front |
| **⌘E** | Edit before pasting |
| **⌥S** | Pick it, to paste several together |
| **⌘S** | Save as a snippet, or edit one |
| **⌘N** | New snippet |
| **⌘Delete** | Remove |

**⌘E** opens a text item in a small editor. Save it to change the item in your history, or press **⌘Return** to save and paste it straight away. Text that was copied with formatting is edited as its words, and Markdown still becomes lists and bold when pasted. Pictures, files and one-paste passwords can’t be edited.
</details>

<details>
<summary><b>Pasting several copies</b></summary>
<br>

**Together.** Open the cards with **⇧⌘V**. Press **⌥S** or ⌘-click to pick the first card, then click any other cards you want. Click a picked card again to deselect it. The numbers show the paste order.

You can pick several pictures or mix pictures, files and text. Text alone becomes one block with each copy on a new line. When you include pictures or files, DweckPaste puts the individual items on the clipboard together. If an app accepts only one item or one kind of content, use **⌘Return** and then **⌘V** for each card.

**Photos.** Photos copied together stay together on one card. Scroll over it, or select it and press **↑** or **↓**, to flip through them. Pasting the card pastes them all. To use them separately, right-click the card and choose **Expand into Cards**. Picture files copied together in Finder work the same way. DweckPaste reads picture files to show them, even a single one, so macOS may ask you to allow access to their folder.

**Photos inside text.** Text copied with photos in it, as from Notes or TextEdit, keeps them. The card shows the first photo, **Space** shows all of it, and pasting puts the photos back where the app accepts them. Such text keeps its original format in Word and rich text apps, and can’t be edited. Text from a web page often only links to its photos. DweckPaste gets those the first time the card is shown, with the same limits and the same off switch as link previews.

| With cards picked | |
|---|---|
| **Return** | Paste the picks together |
| **⇧Return** | Paste plain text, including file paths and words read from pictures. Pictures without words stay pictures |
| **⌥Return** or **⌘C** | Copy the picks without pasting |
| **⌘Return** | Queue the picks for pasting one at a time |
| **Esc** | Clear the picks |

**One at a time.** Set a simple list shortcut in **Settings > Shortcuts** and allow pasting when prompted. The default shortcut is ⌘V. Click the menu bar icon and choose **Paste Copies in Order**. Copy as many things as you need, then press ⌘V once for each: the first ⌘V pastes the first thing you copied, the next ⌘V the second, and so on. After the last one, ⌘V pastes normally again.

While copies are waiting, the menu bar icon becomes a stack with the number left. Hold ⌘ after V to see them. To stop early, hold ⌘ and press **Esc**, or choose Paste Copies in Order again.

Text blocks and individual pastes use the formatting rules for the receiving app. Mixed selections keep the original formats. A one-paste password can wait its turn in a queue and is excluded from combined copies.
</details>

<details>
<summary><b>Snippets</b></summary>
<br>

Select a card and press **⌘S**, or right-click it and choose **Save as Snippet**, then give it a name.

- A snippet stays pinned to the front, under its name. A history limit never removes it, and Clear History leaves it alone unless you tick the box to delete pinned items too.
- Search finds it by its name as well as its words, in the cards and in the ⌘V list.
- To write one from nothing, press **⌘N** in the cards, click the **+** beside the search, or choose **New Snippet** from the menu bar icon. Press **⌘S** on a snippet to change its name or its text.
- It pastes like any other copy, so one snippet written with "- " lists and \*\*bold\*\* arrives as a real list in Word and as rich text in Mail.
</details>

<details>
<summary><b>Rules and tidying for each app</b></summary>
<br>

In **Settings > Formatting**, choose rich text, Markdown or clean plain text for any app, and choose how text is tidied on its way in.

Two clean-ups are on from the start:

- **Tracking comes out of links.** `utm_source`, `fbclid`, `gclid` and the like go. The rest of the link stays exactly as it was.
- **Invisible characters go.** These are the zero-width characters and non-breaking spaces that AI chats and web pages leave behind.

Two more are there if you want them: trimming blank space from the ends and from piles of blank lines, and making quotes all straight or all curly. Set them for every app, or differently for one.

**Keep original format** lets DweckPaste tidy plain text, HTML and URLs. RTF and web archives stay intact, so an app that reads those versions may still show the original text. Code blocks and recognized passwords skip clean-ups. Pasting back into the source app or choosing plain paste also skips them. Your history keeps the original copy. DweckPaste also leaves files, pictures and copies from Word, Excel, PowerPoint, Outlook and OneNote alone.
</details>

<details>
<summary><b>Passwords and privacy</b></summary>
<br>

By default, a recognized password appears as **Password**. DweckPaste holds it in memory until it sends a paste or five minutes pass. Deleting the card also clears that password from the clipboard if it’s still there.

DweckPaste can only count pastes it sends. Using another app’s Paste menu, or pressing ⌘V when DweckPaste doesn’t handle that shortcut, can leave the password available until it expires. The receiving app gets a moment to read the clipboard after a paste.

In **Settings > Privacy > Keep passwords**, choose **Never** to leave recognized passwords out of history. **Like other copies** makes them visible in history and saves them to disk when history saving is on. They have no automatic five-minute expiry in that mode.

DweckPaste recognizes password markers and copies from Apple Passwords, Keychain Access and 1Password. An unmarked password copied from a note or web page looks like ordinary text. Option-Shift-click the menu bar icon before copying to skip it.

Showing a link’s card may fetch a page and its preview image. DweckPaste skips shortened card text and checks the page, redirects and image addresses for signs of private links. It gets the photos in text copied from a web page the same way, and leaves out icons, hidden pictures and anything copied from a mail app. Turn off **Settings > Privacy > Show link previews and web photos** to prevent these requests.

Once a day DweckPaste asks GitHub for the newest version's number, and sends nothing about you or your copies. Reading the words in pictures can be turned off in Settings > History.
</details>

## Questions

<details>
<summary><b>Why does it need the Accessibility permission?</b></summary>
<br>
macOS requires it for any app that presses ⌘V for you. Without it, formatting still works and you can still copy from your history, but you press ⌘V yourself.
</details>

<details>
<summary><b>How do I update?</b></summary>
<br>
DweckPaste looks for a new version once a day. When there is one, a dot appears on its menu bar icon. Open the menu and choose **Update to…**, and it downloads the new version, checks that it really is DweckPaste, puts it in place of the old one and reopens. Your history, settings and permissions are kept.

To look right now, choose **Check for Updates…** in the menu. To stop the daily look, turn off **Check for updates automatically** in Settings > General.

Version 0.1.7 and older can't do this. For those, quit DweckPaste, download it again, and choose Replace when you drag it to Applications.
</details>

<details>
<summary><b>How do I remove it?</b></summary>
<br>
Quit DweckPaste and drag it to the Trash. To delete your history too, delete the folder <code>~/Library/Application Support/DweckPaste</code>.
</details>

<details>
<summary><b>Is it finished?</b></summary>
<br>
It's in beta, so expect changes. If something pastes badly, <a href="https://github.com/mattmahowald/DweckPaste/issues">open an issue</a> and say which app you copied from and which you pasted into.
</details>

---

<div align="center">

**[Download DweckPaste](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)** · [Build it yourself](DEVELOPING.md)

</div>
