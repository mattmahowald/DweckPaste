<div align="center">

<img src="docs/icon.png" alt="" width="112">

# DweckPaste

**Copy from Claude. Paste into Word. Keep your bullets.**

DweckPaste is a free Mac menu bar app that fixes formatting as you paste, and remembers everything you copy.

### [Download for Mac](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)

macOS 14 or later, Apple silicon or Intel. [How to install](#install)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/cards-dark.png">
  <img src="docs/cards.png" alt="DweckPaste's history as a row of cards: a pinned note, a hidden password, a list copied from Claude, a link with its title and picture, and a picture" width="100%">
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
- **In every other app**, your copy is left alone until you add a rule. Choose rich text, Markdown or clean plain text for each app.

Nested lists, numbering, tables, links, quotes and code come across too. Copies from Office apps, files and pictures are never changed.

## Cleaner text, too

DweckPaste also tidies text on its way into another app. Two clean-ups are on from the start:

- **Tracking comes out of links.** `utm_source`, `fbclid`, `gclid` and the like go. The rest of the link stays exactly as it was.
- **Invisible characters go.** These are the zero-width characters and non-breaking spaces that AI chats and web pages leave behind.

Two more are there if you want them: trimming blank space from the ends and from piles of blank lines, and making quotes all straight or all curly. Choose them in **Settings > App Rules**, for every app or differently for one.

Your history keeps what you copied, so nothing is lost. Code is never tidied, and neither are passwords, files, pictures or copies from Office apps. A copy pasted straight back into the app it came from is left exactly as it was, and so is anything you paste as plain text.

## Your history, still under ⌘V

A quick ⌘V pastes the way it always has. Keep ⌘ held and your recent copies appear.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/list-dark.png">
  <img src="docs/list.png" alt="The simple list of recent copies, and the same list being searched" width="100%">
</picture>

| While holding ⌘ | |
|---|---|
| Tap **V** | Go to an older copy |
| Let go | Paste it |
| Tap **F** | Search, then let go and type |
| Press **Esc** | Close without pasting |

## Everything you copied, at a glance

Press **⇧⌘V** to see your history as cards: text, links with their title and picture, colors, pictures and files. Start typing to search it all. Pictures are found by the words in them, so a screenshot turns up when you type something it says.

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

**⌘E** opens a text item in a small editor. Save it to change the item in your history, or press **⌘Return** to save and paste it straight away. Text that was copied with formatting is edited as its words, and Markdown still becomes lists and bold when pasted. Pictures, files and passwords can't be edited.

Your history has no size limit unless you set one, and you can change both shortcuts.

## Several copies at once

**As one block.** In the cards, press **⌥S** on each copy you want, or ⌘-click it. They are numbered in the order you pick them, and paste in that order, each starting on a new line.

| With cards picked | |
|---|---|
| **Return** | Paste them as one block |
| **⇧Return** | Paste the block as plain text |
| **⌥Return** | Copy the block without pasting |
| **⌘Return** | Paste them one at a time instead |
| **Esc** | Clear the picks |

**One at a time.** Click the menu bar icon and choose **Paste Copies in Order**. Copy as many things as you need, then press ⌘V once for each: the first ⌘V pastes the first thing you copied, the next ⌘V the second, and so on. After the last one, ⌘V pastes normally again.

While copies are waiting, the menu bar icon becomes a stack with the number left. Hold ⌘ after V to see them. To stop early, hold ⌘ and press **Esc**, or choose Paste Copies in Order again.

Either way, lists and headings are fixed for the app you paste into, as with any other copy. Only text can be joined into a block. A password is never joined, and when it is pasted in turn it still disappears after that one paste.

## Snippets for what you paste again and again

Give a copy a name and it becomes a snippet: an email sign-off, your address, the reply you send every week. Select its card and press **⌘S**, or right-click it and choose **Save as Snippet**.

- A snippet stays pinned to the front, under its name. A history limit never removes it, and Clear History leaves it alone unless you tick the box to delete pinned items too.
- Search finds it by its name as well as its words, in the cards and in the ⌘V list.
- To write one from nothing, press **⌘N** in the cards, click the **+** beside the search, or choose **New Snippet** from the menu bar icon. Press **⌘S** on a snippet to change its name or its text.
- It pastes like any other copy, so one snippet written with "- " lists and \*\*bold\*\* arrives as a real list in Word and as rich text in Mail.

## Careful with passwords

A password copied from a password manager shows only as "Password". It is never saved to disk, and it disappears after one paste, or after 5 minutes if you don't use it.

DweckPaste can only recognize passwords that come from a password app or are marked as passwords. One copied from a note or a web page looks like any other text, so it is kept. To leave something out, Option-Shift-click the menu bar icon first and your next copy is skipped.

## Private by design

- There is no account, no tracking and no cloud. Your history stays on your Mac.
- Only two things use the internet: link previews and the check for updates. Showing a link's card visits that site once. Links that look private are skipped, and you can turn previews off.
- Once a day DweckPaste asks GitHub for the newest version's number. It sends nothing about you or your copies, and you can turn this off.
- The words in your pictures are read on your Mac, by macOS itself. Nothing is sent anywhere, and you can turn this off.
- You can ignore any app, or pause the history by Option-clicking the menu bar icon.
- Your saved history is encrypted. Its key is made on your Mac and kept in your Keychain, so the file means nothing to an app that reads it directly, or to anyone who gets hold of a copy or a backup of it without your Keychain.
- It isn't a vault. Software running as you that macOS lets into your Keychain could still get the key, and while DweckPaste is running your copies are in its memory, like the clipboard itself.

## Install

1. **[Download DweckPaste](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)** and open the file.
2. Drag DweckPaste onto Applications, then open it from there.
3. macOS asks if you're sure, because it came from the internet. Click **Open**.
4. To let DweckPaste paste for you, turn it on in **System Settings > Privacy & Security > Accessibility**. The ⌘V list needs this.

Look for the clipboard icon at the top of your screen.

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
Quit DweckPaste and drag it to the Trash. To delete your history too, delete the folder <code>~/Library/Application Support/DweckPaste</code>. Its key is the item named "DweckPaste history key" in Keychain Access, which you can delete as well.
</details>

<details>
<summary><b>Is my history safe from other apps?</b></summary>
<br>
Safer, not safe. The saved history is encrypted with a key kept in your Mac's Keychain, so an app that opens the file sees nothing it can use, and neither does anyone with a backup or a copy of just that file. macOS gives the key to DweckPaste without asking and makes other apps ask you first, but it can't stop everything: software that is running as you and gets into your Keychain can read the key, and anything on the clipboard can be read by any app while it is there. If macOS ever shows a message that DweckPaste wants to use your Keychain, that is DweckPaste asking for its own key. If the key is lost, the history can't be opened by anyone, including you. DweckPaste keeps the file, tells you, and starts a new one.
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
