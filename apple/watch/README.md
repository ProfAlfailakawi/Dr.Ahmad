# Apple Watch: د. أحمد (phase 6, spec §6.5, level أ)

The watch is a **remote for the iPhone's one player hub**. It never plays sound itself.

## What the wrist shows

| Place | What it shows |
|---|---|
| Player page | What plays on the iPhone now (a council recording, an article read aloud, or the radio): title, kind, a bar that runs by itself, play/pause, back 15 s, forward 15 s, next (council only), the iPhone's volume with the Crown, the sleep timer |
| Short list | «أكمل الاستماع» (the last council recording, from where it was left), «أحدث حلقة», «مقال اليوم» (opens on the iPhone), «الإذاعة» (opens on the iPhone) |
| Faces | circular, corner, inline and rectangular: what plays (minutes left), else «جديد: حلقة» for two days, else «أكمل الاستماع», else the app |
| Smart Stack | rises while something plays (1.0), while a recording rests (0.5), for a new recording (0.6), at the usual listening hour when there is something to offer (0.4), for «انتهى» (0.2) |
| Action button | play/pause (an App Shortcut that sends the same command) |

The seven states use the kit's words: waiting (first run), stale (with «آخر تحديث …»), and so on. A counter is never drawn from a
reading older than 12 hours and never freezes at 0:00: a recording that ran out says «انتهى» for three minutes, then leaves.

## Data flow

```
DrPlayer (council, native)   ┐
page <audio> (article, radio) ┼─► DrLive (the one hub) ─► DrWatchLink ─► WatchKitPhoneLink ─► watch (DrWristInbox)
                              ┘            ▲                                                       │
                                           └──── performFromWatch ◄── didReceiveMessage ◄──────────┘ (DrWristCommand)
```

- `DrLive.wristMoment` is the same decision the Lock Screen card uses (without the person's hide and card switches, which are
  about the card, not the watch).
- `DrLive.performFromWatch` reaches the right player through the same routing as the card's buttons, and does nothing when
  nothing plays (it never takes a card down).
- A command older than 10 s (the watch was out of reach) is dropped, never played late.
- «أكمل الاستماع» and «أحدث حلقة» call `DrPlayer.play` on the iPhone. The resume point is kept on the iPhone only
  (`dr.wrist.resume`), as is the usual listening hour (`dr.wrist.habit`: only the start moments, nothing about what was heard).
- «افتح على الهاتف» is Handoff `com.dralfailakawi.library.watch.open` with one of three fixed routes: `listen`,
  `today-article`, `radio`.

## Privacy (§2.6)

What leaves the iPhone: a public title (an episode's own title, not the question it answers; an article title; the radio's
programme), length, position, play state, the sleep timer, the next-available flag, the number of other sources, the usual hour.
Never: account, name, address, phone, amounts, grades, ranks, message or mail text, book text. The watch makes no network call
and has no sign-in. `apple/NativeTests/Tests/DrWatchTests` scans every watch file and the sender, and lists every wrist string.

## Haptics

None. §6.5 names no haptic moment for this app, so the watch app does not use the kit's `WatchReceiver` (which taps on arrival)
or `WatchKitHaptic`; it has its own inbox.

## Flags and gaps

- `DrWristFlags.standalonePlayback = false`: playing from the watch without the iPhone waits on the owner's decision §9.5.
  The recordings are public https files, so it would be possible later; nothing for it is built.
- The owner's face («رسائل جديدة: 3») and the episode production screen are **not built**: the iPhone app holds no owner sign-in,
  message count or production data to send (the app reads the public site only).
- Not verified on a device: starting a recording from a watch message while the iPhone app is in the background, the Crown
  volume control (`WKInterfaceVolumeControl(origin: .companion)`), and opening `/radio` through the shell from Handoff.
