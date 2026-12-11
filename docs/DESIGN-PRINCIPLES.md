# Design principles

One set of rules for every screen on Linux, macOS and Windows. A change that breaks one of these is a bug.

## How it feels

1. **Calm and minimal.** Black, white and one accent. White space does the work. Colour carries meaning only: green is on or working, red is a real failure or something destructive, and nothing else is red.
2. **One thing at a time.** One main action per screen, as a pill button. Everything else is quiet text.
3. **Starts by itself.** Discovery, playback and checks begin without being asked. Nothing says "press play".

## What it says

4. **Say exactly what to do.** Short imperative steps, in the order the person does them, with what they will see at each step. Nobody should need a manual, a search engine or Claude.
5. **Plain words.** "Camera", "memory card", "network cable". Terms like HomeKit, mDNS or SRTP appear only inside a collapsed technical section, never in a headline or a step.
6. **Be honest.** Show what the device confirms, never a guess. If something is not available on this system, say so plainly and offer the route that works.
7. **Never blame the person.** Say what happened and what to do next.

## How it behaves

8. **Waiting is motion, not words.** A transient state (starting, checking, applying) is a quiet animation or a dimmed control. Never a sentence like "Waiting for camera…".
9. **Nothing moves.** A transient state never changes the layout. Controls do not shift, wrap or jump while something loads; reserve the space or overlay it.
10. **Quiet by default, loud only for danger.** Destructive actions are hidden until needed (hover, long-press), always confirm, and never discard credentials: they are backed up privately first.
11. **Recoverable.** Every failure screen offers the next step: check again, find the camera, start over.

## How it is built

12. **Few components, used the same way.** Pill primary button, plain text button, card (one radius, one shadow), sheet, list row, switch, step list. Reuse them; do not invent a variant.
13. **One scale.** Spacing, type and radius come from the tokens in `ui/src/app.css`. No hard-coded one-off values.
14. **Accessible.** Real buttons and labels, keyboard operable, visible focus, `aria-live` for changes that matter, and no animation for people who ask for reduced motion.
15. **Private.** Keys, PINs and Wi-Fi passwords are never shown after entry, logged or put in a URL. Reveal only on an explicit eye toggle.
16. **Same everywhere.** Platform differences (for example no Bluetooth yet) are a short honest note, never a broken or empty screen.

## Checklist before a UI change ships

- Can someone finish it with no outside help?
- Does any text describe waiting? Replace it with motion.
- Does anything shift while loading?
- Is red used only for failure or danger?
- Is there a technical word in a headline or step?
- Works with keyboard only and with reduced motion?

## Confirmations and sheets

A confirmation is a centred sheet over a dimmed page, never a box drawn inside another element. It sizes to its content, so text is never clipped and buttons never overflow. Escape and a tap outside close it. The main action is a solid pill; Cancel is plain text; a destructive alternative is plain red text.
