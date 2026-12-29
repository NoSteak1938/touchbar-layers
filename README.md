# TouchBar Layers

Your Claude and ChatGPT (Codex) limits on the Touch Bar, plus what they're doing right now and buttons to approve or deny what they ask for.


https://github.com/user-attachments/assets/b2705890-d353-42c3-9ad1-196c43e4578f


![The bar filling up, Claude working, an approval, ChatGPT taking over, an error and a full context](docs/screens/demo.gif)

This is a fork of [Genesius001/touchbar-layers](https://github.com/Genesius001/touchbar-layers), which did the hard part: getting the limits and drawing on the Touch Bar. I gave the whole app a new look and added the activity, the approvals and the rest of what's below. If you'd rather see percent *left*, in color, go with the original.

The pictures here use made-up numbers.

- [Reading the bar](#reading-the-bar)
- [Gestures](#gestures)
- [What the words mean](#what-the-words-mean)
- [Approving from the Touch Bar](#approving-from-the-touch-bar)
- [What you need](#what-you-need)
- [Install](#install)
- [Permissions](#permissions)
- [Good to know](#good-to-know)
- [Make it yours](#make-it-yours)
- [Privacy](#privacy)
- [Uninstall](#uninstall)

## Reading the bar

![The parts of the meter: assistant, used so far, time marker, reset, weekly window](docs/screens/anatomy.png)

The bar fills up as you use your limit. The small white line is the clock: it shows how much of the 5 hours (or 7 days) has gone by. Compare the two and you know if you're going too fast.

![On pace, too fast, and above 80%](docs/screens/pace.png)

If a number has a `~` in front and the bar turns gray, the data is more than 30 minutes old. `N/A` means there's no data yet.

## Gestures

![Where to tap, swipe and hold](docs/screens/gestures.png)

| Do this | And this happens |
|---|---|
| Tap the meter | Opens the app of the assistant on screen |
| Hold the meter | Fetches fresh numbers now |
| Tap or swipe the 7d area | Switches between weekly use and context |
| Tap or swipe the right corner | Next page: time, date, forecast |
| Hold the right corner for a second | Shows or hides the [call button](#voice-calls) |
| Hold both ends at once, half a second | Switches the font |
| Tap ✕ | Closes the bar. A small usage bar icon stays in the Control Strip |
| Tap that icon | Brings the bar back |

Whatever you choose is remembered.

![The usage bar icon in the Control Strip](docs/screens/tray.png)

### Weekly use or context

![Weekly use, context, and context above 80%](docs/screens/context.png)

Context is how full the last conversation is, measured against the point where Claude Code compacts it. It shows up after Claude's first answer. If the one you're *not* looking at goes above 80%, it takes over for 5 seconds and then goes away. It does that once, so it won't nag you.

Codex doesn't report its context, so for ChatGPT this spot is always weekly use.

### Right corner

![Temperature and time, date and time, forecast](docs/screens/corner.png)

### Font

![The meter in SF Mono and in SF Sans](docs/screens/fonts.png)

Put one finger on the 5h meter and another on the clock, and hold. The bar fades out and comes back in the other font. It works on the Status and Apps layers too: hold the first tile and the clock.

## What the words mean

While the assistant works, the 7d area tells you what it's doing and for how long.

| On the bar | Meaning |
|---|---|
| <img src="docs/screens/state-thinking.png" width="300" alt="Thinking, 12 seconds"> | Working. You'll also see Reading, Editing, Running, Searching and Delegating |
| <img src="docs/screens/state-controlling.png" width="300" alt="Controlling, with an orange dot"> | It's using your screen or your Chrome. The dot pulses until it stops |
| <img src="docs/screens/state-yourturn.png" width="300" alt="Your turn"> | It asked you something, or has a plan for you to read |
| <img src="docs/screens/state-approve.png" width="300" alt="Run, with approve and deny buttons"> | It wants permission |
| **On call** or **Muted**, with a breathing dot | You're on a voice call with Claude. See [Voice calls](#voice-calls) |
| <img src="docs/screens/state-done.png" width="300" alt="Done, 25 seconds"> | Finished. Goes away after 5 seconds |
| <img src="docs/screens/state-error.png" width="300" alt="Error"> | The turn failed. **Limit reached** looks the same |
| <img src="docs/screens/state-closed.png" width="170" alt="Two buttons, one with the Claude icon and one with the ChatGPT icon"> | Both apps are closed. Tap one to open it, or to get it if it isn't on your Mac |

With both assistants in use, an icon shows which one you're looking at. The bar follows whichever did something last.

![Claude with an orange accent, ChatGPT with a green one](docs/screens/assistants.png)

## Approving from the Touch Bar

When Claude Code or Codex asks for permission, ✓ and ✕ appear next to a word that says what for: Run, Edit, Read, Web and so on.

- ✓ allows it **once**. It never creates an "always allow" rule.
- ✕ denies it, and the assistant is told so.
- You can still answer on screen. If you do, the buttons go away.
- Nothing is ever approved by itself. If you don't touch the bar for 5 minutes, the buttons give up and the question on screen is all that's left.
- The buttons ignore taps for the first 0.7 seconds, in case one appears right under your finger.
- With more than one request waiting you'll see `1/2`.

The bar tells you the *kind* of action, not the details. If you're not sure what you'd be allowing, read it on screen first.

## Voice calls

![Hold the corner to get the call button, tap it to call, then mute or hang up](docs/screens/call.png)

To call Claude, hold the right corner for a second until you see the button with five bars, and tap it. It brings the Claude app to the front and calls from the conversation that's open in the Code tab. The button stays there until you hold it for a second again.

During a call in the Code tab, the bar says **On call**, and the right corner has two buttons: one mutes the microphone, the other, where the call button was, ends the call. They show up for calls you start in the app too, and when the call is over the corner goes back to what it was showing. Muting in Claude shows on the bar too, and it only mutes the call, not your Mac.

The Claude app has no command for this, so the bar presses Claude's own buttons, and macOS requires the Accessibility permission for that. While the call button is showing, the app asks Claude to keep its buttons ready, so the call starts sooner, in about 3 seconds; hidden, it doesn't. Until you allow it the buttons are gray, and the first tap explains it. If an update of Claude renames its buttons, a tap just opens Claude.

The buttons ignore taps for 0.7 seconds after a call starts or ends, so a double tap doesn't hang up.

## What you need

- A MacBook Pro with a Touch Bar, Apple Silicon or Intel, on macOS 15 or later
- [Node.js](https://nodejs.org) 18 or newer
- Xcode Command Line Tools: `xcode-select --install`
- For Claude: the Claude desktop app and a Pro or Max plan
- For ChatGPT: the ChatGPT desktop app (or the Codex one), signed in

You can use just one of the two.

I built and use this on a 13-inch M2 on macOS 15.4. **The Codex activity and buttons have only been tested with simulated events so far**, so if you use Codex, I'd love to hear how it goes. Same for Intel Macs.

## Install

```bash
git clone https://github.com/NoSteak1938/touchbar-layers.git
cd touchbar-layers
./scripts/install.sh
```

Then, once:

1. **Sign in to Claude Code.** Run `~/.local/bin/claude` in Terminal and follow the steps. Until then, and whenever the sign-in expires, the bar says **Sign in to Claude Code**.
2. **Turn on the activity and the buttons.** This is a separate step because it adds hooks to your Claude Code and Codex settings:

   ```bash
   node scripts/approvals.mjs on
   ```

   Add `claude` or `codex` at the end to do only one. A copy of your settings is saved next to the original first. Codex also needs you to open `/hooks` and trust the new ones. To undo it, run the same thing with `off`.

Want to see everything without waiting for it to happen? This plays a tour with fake data and then puts the bar back:

```bash
node scripts/demo.mjs          # everything
node scripts/demo.mjs video    # the 37-second version, good for filming
```

To update, pull and run `./scripts/install.sh` again. Your layout and settings stay as they are. If you use the buttons, run `approvals.mjs on` again too.

Coming from the original? The installer removes its <kbd>Fn</kbd> menu and gives the key back the way you had it.

## Permissions

| What | Why | Do you need it? |
|---|---|---|
| Location | Local temperature and forecast. macOS asks the first time | No. Say no and you get the city in `settings.json`, which is Cupertino until you change it |
| Hooks in Claude Code and Codex | Tells the bar what's going on and carries your ✓ or ✕ | Only for activity and buttons |
| Accessibility | Starts, mutes and ends voice calls with Claude. Asked for the first time you tap one of those buttons | Only for the call buttons |

It doesn't ask for Screen Recording, Full Disk Access or your Keychain.

The installer also adds two things that start when you log in (the app and the collector that fetches the numbers) and a status line for Claude Code. If you already have a status line, yours stays.

macOS may ask for your location again after an update, and you'll need to allow Accessibility again if you use the call buttons. That's because the app is built on your Mac and isn't signed with a paid Apple certificate.

## Good to know

- **The desktop app has to be open** for the meter to show, even if you only use Claude Code in Terminal. With both apps closed you get two buttons to open them.
- Numbers refresh every 3 minutes while you're using them up, and about every 20 when nothing changes. Claude Code in Terminal reports its own as it works, so those can move sooner. With both apps closed, nothing is checked until you open one.
- The limits cover your whole account, including the web and your other devices.
- The bar speaks English, Portuguese or Spanish, following your Mac's first language.
- The <kbd>Fn</kbd> key is yours. What it shows on the Touch Bar is up to you, in System Settings → Keyboard → Touch Bar Settings.
- If you turn on *Reduce motion* in macOS, the light sweep and the wipe between assistants go away.
- Drawing on the whole Touch Bar takes a private Apple API, the same one MTMR and Pock use. It works on macOS 15, but an update could break it.

## Make it yours

Your files are in `~/Library/Application Support/touchbar-layers/`. After editing, switch to another layer and back, from the menu bar.

**Follow ChatGPT by default.** In `profiles.json`, find the `quota` item and change it to:

```json
{
  "type": "quota",
  "provider": "codex",
  "onTap": { "action": "launchApp", "app": "/Applications/ChatGPT.app" },
  "onLongPress": { "action": "refreshQuota" }
}
```

**Set the city yourself.** In `settings.json`:

```json
{
  "location": { "auto": false },
  "weather": { "name": "Lisbon", "lat": 38.72, "lon": -9.14 }
}
```

### Other layers

To switch, use the **TB** menu at the top of the screen. It shows the layer you're on, like **TB·AI**. The layers come from the original project, with a general style update so they all match: same font, same grays, weather and time in the same corner.

| Layer | What it shows |
|---|---|
| AI | Everything described above |
| Status | Prices and exchange rates, VPN (green when it's on), disk space, battery (when unplugged), weather and time |
| Apps | Your apps, one tap away, with weather and time |
| System Controls | Apple's brightness, volume and media keys |
| Native | The usual buttons of the app you're in |

You can add, remove and reorder tiles in `profiles.json`. The types are `quota`, `miniStatus`, `appIcon`, `value`, `clock`, `vpn`, `disk`, `battery`, `weatherIcon`, `text` and `flexibleSpace`. A `value` tile takes `crypto:ETH` or `fx:EUR/USD` as its `source`. To go back to the default layout, run `./scripts/install.sh --reset-profiles`.

## Privacy

- **Your sign-ins aren't touched.** Claude's numbers come from Claude Code's own `/usage` command, and Codex's from its local app server. Checking them doesn't use up your limit.
- **Your conversations stay put.** The hooks send the bar the name of the tool, the session's ID, how many tokens are in use and a short fingerprint of the request. Not your prompts, not your code. It all goes through a local socket only your user can open.
- **Voice calls aren't listened to.** The bar sees that Claude is using the microphone, not what it hears. In Claude's window it looks only for the call, microphone and end buttons. Without the permission, it looks for the call's mark in the recent conversation files on your Mac, and keeps none of the text.
- **Weather** sends your location to [Open-Meteo](https://open-meteo.com), rounded to about 11 km.
- **Prices** on the Status layer come from Coinbase and open.er-api.com, and only for the tiles you have.

## Uninstall

```bash
./scripts/uninstall.sh --dry-run   # just shows what it would remove
./scripts/uninstall.sh
```

Your original Touch Bar settings come back, and the hooks, the status line and the app go away. Node.js and your sign-ins stay.

## Working on it

```bash
node --test test/*.test.mjs
swiftc app/Sources/Activity.swift test/activity/main.swift -o /tmp/activity-test && /tmp/activity-test
swiftc $(ls app/Sources/*.swift | grep -v main.swift) test/call/main.swift -o /tmp/call-test && /tmp/call-test
./scripts/build-app.sh
```

The app is in `app/Sources`, the part that fetches the numbers is `ai-quota.mjs` and `lib`, and the hook is `scripts/approve-hook.mjs`. See [CONTRIBUTING](CONTRIBUTING.md) before sending a pull request.

## Credits

Thanks to [Genesius001](https://github.com/Genesius001) and everyone who contributed to the [original](https://github.com/Genesius001/touchbar-layers). [MIT license](LICENSE), same as theirs.

The MacBook in the video is based on [Macbook Pro 13 inch 2020](https://sketchfab.com/3d-models/macbook-pro-13-inch-2020-efab224280fd4c3993c808107f7c0b38) by [timblewee](https://sketchfab.com/timblewee), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The lighting, the animation and the bar's picture were added.

Not affiliated with Apple, Anthropic or OpenAI. Claude, ChatGPT, Codex and Touch Bar belong to their owners.
