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

Press **⇧⌘V** to see your history as cards: text, links with their title and picture, colors, pictures and files. Start typing to search it all.

| In the cards | |
|---|---|
| **Return** | Paste |
| **⇧Return** | Paste as plain text |
| **⌥Return** | Copy without pasting |
| **⌘1** to **⌘9** | Paste by number |
| **Space** | Preview |
| **⌥P** | Pin to the front |
| **⌘E** | Edit before pasting |
| **⌘Delete** | Remove |

**⌘E** opens a text item in a small editor. Save it to change the item in your history, or press **⌘Return** to save and paste it straight away. Text that was copied with formatting is edited as its words, and Markdown still becomes lists and bold when pasted. Pictures, files and passwords can't be edited.

Your history has no size limit unless you set one, and you can change both shortcuts.

## Careful with passwords

A password copied from a password manager shows only as "Password". It is never saved to disk, and it disappears after one paste, or after 5 minutes if you don't use it.

DweckPaste can only recognize passwords that come from a password app or are marked as passwords. One copied from a note or a web page looks like any other text, so it is kept. To leave something out, Option-Shift-click the menu bar icon first and your next copy is skipped.

## Private by design

- There is no account, no tracking and no cloud. Your history stays on your Mac.
- Link previews are the only thing that uses the internet. Showing a link's card visits that site once. Links that look private are skipped, and you can turn previews off.
- You can ignore any app, or pause the history by Option-clicking the menu bar icon.
- The history file isn't encrypted. Other accounts on your Mac can't open it, but apps running under yours could.

## Install

1. **[Download DweckPaste](https://github.com/mattmahowald/DweckPaste/releases/latest/download/DweckPaste.dmg)** and open the file.
2. Drag DweckPaste onto Applications, then open it from there.
3. macOS says it can't check the app, because DweckPaste isn't registered with Apple. Click **Done**, not Move to Trash.
4. Go to **System Settings > Privacy & Security**, scroll down to **Security**, and click **Open Anyway**.
5. To let DweckPaste paste for you, turn it on in **System Settings > Privacy & Security > Accessibility**. The ⌘V list needs this.

Look for the clipboard icon at the top of your screen.

## Questions

<details>
<summary><b>Why does macOS warn me about it?</b></summary>
<br>
Apple charges developers a yearly fee to have their apps checked, and DweckPaste is free and hasn't been through that. Only open it if you downloaded it from this page or got it from someone you trust.
</details>

<details>
<summary><b>Why does it need the Accessibility permission?</b></summary>
<br>
macOS requires it for any app that presses ⌘V for you. Without it, formatting still works and you can still copy from your history, but you press ⌘V yourself.
</details>

<details>
<summary><b>How do I update?</b></summary>
<br>
Quit DweckPaste, download it again, and choose Replace when you drag it to Applications. macOS will ask you to approve the new version. Your history and settings are kept.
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
