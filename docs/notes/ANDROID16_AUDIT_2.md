# Android 16 audit, part 2: notifications, colour, accessibility

Date: 15 Dec 2026, on Messages 1.0.3 (target SDK 36, min SDK 34). Analysis only: nothing has been changed.

## 1. Notifications as conversations

**Already right:** messaging style for chats. Reply, Mark read and Delete carry their meaning for the system
(Wear OS, Android Auto, smart replies). Smart replies are on. OTPs hide the code on the lock screen, show a countdown, and
remove themselves when the code expires. Channels exist per category. The themed icon is present.

| # | Gap | Effect today | Fix | Value | Effort |
|---|---|---|---|---|---|
| N1 | **No conversation shortcuts.** Chats aren't published as long-lived shortcuts, and notifications carry no shortcut ID. | Android 16 treats chat alerts as ordinary notifications: they don't appear in the shade's **Conversations** section, you can't mark a person as a **priority conversation** (which also lets them through Do Not Disturb), there are no per-chat sound/vibration settings, no **bubbles**, no conversation widget, and no direct-share targets. | Publish a shortcut per chat when a notification is posted (and when the user sends), with the person's name and picture. Link the notification to it with a shortcut ID and locus ID. Keep at most about 10 recent shortcuts. | **High.** Google Messages and WhatsApp all do this. | Medium (Kotlin) |
| N2 | **No sender picture.** The sender `Person` has no icon and no `tel:` link. | Notifications show a plain letter. Do Not Disturb can't recognise starred contacts. | Give the sender the contact photo, or the same tile the inbox uses for businesses, and a `tel:` link for people. | Medium | Low |
| N3 | **Only the newest message** is in the notification, plus a "+N more" note. | With 3 unread messages from one person, you read only the last one in the shade. | Show the unread messages (up to about 5) as messaging style is designed to. Keep "+N more" beyond that. Bank and OTP senders can keep showing only the newest. | Medium | Low |
| N4 | **After an inline reply** the notification disappears. | Fine, but Android's pattern briefly shows "You: …" so you can see it went. | Optional: update the notification with your reply, then clear it. | Low | Low |
| N5 | **Channels have no descriptions.** | Android's notification settings list "Transactions", "Updates" etc. with no explanation. | Add a one-line description to each channel. | Low | Trivial |
| N6 | **Android Auto** isn't declared. | Messages don't read out or allow voice replies in the car. | Add the car declaration; the actions it needs are already right. | Low (only if you use Android Auto) | Trivial |

Not a gap: Android 16 groups an app's notifications on its own, so the missing group summary is fine. The OTP's custom
layout uses the decorated style, which is still allowed.

## 2. Dynamic colour (Material You)

Correction to the earlier list: **the app already offers wallpaper colours** (Settings → Appearance → Colors). The
findings are about how well it does it.

| # | Gap | Effect today | Fix | Value | Effort |
|---|---|---|---|---|---|
| C1 | **One colour, then guessed.** The app reads one wallpaper colour and rebuilds a whole palette from it. | It ignores the style picked in Wallpaper & style (Vibrant, Expressive, Monochrome, etc.), so the app's blues and greys can differ from the system's. | Android 14+ (our minimum) gives the exact colour roles the system uses (primary, containers, surfaces...). Read those directly; fall back to the seed only if any are missing. | **High** when wallpaper colours are on | Low to medium |
| C2 | **Colour contrast setting ignored.** Android 14+ has Settings → Accessibility → Colour contrast (standard, medium, high). | Raising contrast changes the system but not this app. | C1 brings contrast with it in wallpaper mode. For the app's blue theme, build the medium and high versions from the same blue. | Medium (accessibility) | Low |
| C3 | **"App theme (Expenza blue)"** is the label in Settings. | Shows another app's name to users. | Rename to "Messages blue" (or just "Blue"). | Must fix | Trivial |
| C4 | **Default is the app's blue.** | Fine, and allowed. Google's apps default to wallpaper colours. | Optional: default new installs to wallpaper colours. | Low | Trivial |

Deliberately fixed colours (not gaps): green for paid, amber for warnings and red for errors carry meaning and should stay
fixed. People's avatar colours stay fixed so a contact keeps the same colour.

## 3. Accessibility

**Already right:**
- every icon button has a label;
- swipe actions, chips, bubbles and the new buttons and menus have TalkBack roles;
- the small switches still have a 48 dp touch area;
- titles are capped at 1.5× so huge text doesn't push them off screen;
- animations stop with "Remove animations";
- body and secondary text pass contrast on white.

| # | Gap | Effect today | Fix | Value | Effort |
|---|---|---|---|---|---|
| A1 | **Green "Paid" button: white on green is 2.5:1** (needs 4.5:1). The same green is used for the check icons and the partly-paid bar (needs 3:1). | Hard to read in sunlight and for low vision. | Darker green in light mode (about #047857, 5.5:1 with white). Dark mode is fine. | **High** | Trivial |
| A2 | **Red text: 3.8:1 on white, 3.4:1 on the grey page** (needs 4.5:1). Used for "Not default — tap to set", "Not sent · Tap to retry" and other warnings. | Error lines are the hardest text to read, exactly where it matters. | Darker red for text in light mode (about #B91C1C, 6.5:1). Keep the bright red for icons and fills. | **High** | Trivial |
| A3 | **Grey text on the grey page: 4.3:1** (needs 4.5:1). Used for the "December ₹2,83,722" group headings, the Auto-pay line and similar text sitting directly on the page, not on a tile. | Just under the line, but on many screens since step 1. | One step darker grey for text on the page (or on all secondary text). | Medium | Trivial |
| A4 | **Unread isn't spoken.** In the inbox, unread chats are only bold and have a dot. | TalkBack users can't tell which chats are new. | Add "Unread" to the row's spoken label (and "OTP, copy code" for the code button). | **High** for TalkBack users | Low |
| A5 | **Fixed heights at large text:** connected buttons (40 dp), some bill-card parts (36–44 dp) and the bottom bar (64 dp). | At 200% text (Android 14+) labels can be clipped. | Let these grow with text size (minimum height instead of fixed). Check each at 200%. | Medium | Low |
| A6 | **Tapping the inbox picture** to select uses a raw tap handler. | TalkBack can't find "select" on the picture. Long-press on the row still works. | Mark the picture as a button labelled "Select". | Low | Trivial |
| A7 | **Not yet verified on the phone:** a full TalkBack walk-through, 200% text, and dark-mode contrast of the new tiles and bubbles. | — | One pass on the phone after A1–A6. | — | — |

## Suggested order

1. **Quick fixes (one build):**
   - colour: C3;
   - contrast: A1, A2, A3;
   - TalkBack: A4, A6;
   - large text: A5;
   - notifications: N5.
2. **Real system colours:** C1 and C2.
3. **Conversation notifications:** N1, N2 and N3 together, since they share the person and picture work. N4 and N6 are optional add-ons.
4. **Check on the phone:** A7, with TalkBack and 200% text.

## Status

- 15 Dec 2026: step 1 quick fixes built: C3, A1, A2, A3, A4, A6, A5 (connected buttons grow; date badges cap at 1.3×)
  and N5. The bottom bar's 64 dp height is left as is: Flutter's navigation bar already limits its label size.
- 15 Dec 2026: step 2 built: C1 (wallpaper mode reads Android's own colour roles, seed as fallback) and C2 (Colour
  contrast: included in the system roles; the blue theme has its own medium and high versions).
- 15 Dec 2026: step 3 built: N1 (conversation shortcuts for chats with people; businesses stay ordinary alerts), N2
  (contact photo or initials picture, tel: link, contacts marked important) and N3 (up to 5 unread messages from
  people). Delete in a notification now refreshes it quietly with the remaining unread. Not done: bubbles (they need a
  small separate screen that can open inside a bubble), N4 and N6.
