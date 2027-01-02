# Touch Bar AI Sidekick

Your Claude and ChatGPT (Codex) limits side by side on the Touch Bar, plus what they're doing right now and buttons to approve or deny what they ask for.

https://github.com/user-attachments/assets/068c8d49-8793-457f-9816-47e0495add0f

![Claude and ChatGPT side by side, each with its 5h limit, and the temperature and the time at the right](docs/screens/both.png)

- **See both limits at once**, and if you're going too fast.
- **Know when it needs you.** Working, waiting for an answer, done or failed, without going back to the window.
- **Allow or deny with a tap**, right on the bar.
- **Call Claude**, mute and hang up.
- The time, the date and the weather when nothing else is going on.

This project started from [Genesius001's touchbar-layers](https://github.com/Genesius001/touchbar-layers), which figured out how to read the limits and draw on the Touch Bar. I gave the whole app a new look and a new name, and it's now only about the assistants. If you'd rather see percent *left*, in color, or have other layers on the bar, go with the original.

The video and the pictures here use made-up numbers.

- [What you need](#what-you-need)
- [Install](#install)
- [First steps](#first-steps)
- [Reading the bar](#reading-the-bar)
- [Two assistants](#two-assistants)
- [Gestures](#gestures)
- [While it works](#while-it-works)
- [Approving from the Touch Bar](#approving-from-the-touch-bar)
- [Voice calls](#voice-calls)
- [Settings](#settings)
- [Permissions](#permissions)
- [Good to know](#good-to-know)
- [Privacy](#privacy)
- [Uninstall](#uninstall)

## What you need

- A MacBook Pro with a Touch Bar, Apple Silicon or Intel, on macOS 15 or later
- [Node.js](https://nodejs.org) 18 or newer
- Xcode Command Line Tools: `xcode-select --install`
- For Claude: the Claude desktop app and a Pro or Max plan
- For ChatGPT: the ChatGPT desktop app (or the Codex one), signed in

You can use just one of the two.

This is a beta. I built and use it on a 13-inch M2 on macOS 15.4. **Everything about Codex has only been tested with made-up data so far**, so if you use it, I'd love to hear how it goes. Same for Intel Macs.

## Install

```bash
git clone https://github.com/NoSteak1938/touch-bar-ai-sidekick.git
cd touch-bar-ai-sidekick
./scripts/install.sh
```

To update, pull and run `./scripts/install.sh` again. Your settings stay as they are. If you use the buttons, run `approvals.mjs on` again too.

**Coming from TouchBar Layers**, the old name of this app, or from the original? Just install. It takes the old one's place, brings your settings and hooks along, and gives back the <kbd>Fn</kbd> key if an older version took it over. The original's other layers don't come along, but their file stays where it was. macOS will ask for the permissions again, because to it this is a new app, and Codex asks you to trust the hooks again in `/hooks`.

## First steps

1. **Sign in to Claude Code.** Run `~/.local/bin/claude` in Terminal and follow the steps. Until then, and whenever the sign-in expires, the bar says **Sign in to Claude Code**.
2. **Choose the weather.** macOS asks for your location. Allow it, or say no and choose a city in the window that opens. You can also skip it and see only the time and the date.
3. **Turn on the activity and the buttons.** This is a separate step because it adds hooks to your Claude Code and Codex settings:

   ```bash
   node scripts/approvals.mjs on
   ```

   Add `claude` or `codex` at the end to do only one. A copy of your settings is saved next to the original first. Codex also needs you to open `/hooks` and trust the new ones. To undo it, run the same thing with `off`.
4. **Open Claude, ChatGPT or both.** The limits show up on the bar.
5. **Take the tour**, if you want to see it working without waiting for it to happen. It uses made-up data and then puts the bar back:

   ```bash
   node scripts/demo.mjs          # the whole tour
   node scripts/demo.mjs video    # the 30-second version, good for filming
   ```

## Reading the bar

![The parts of the meter: back, used so far, bar, time marker, reset, weekly window](docs/screens/anatomy.png)

The bar fills up as you use your limit. The small white line is the clock: it shows how much of the 5 hours (or 7 days) has gone by. Compare the two and you know if you're going too fast.

![On pace, too fast, and above 80%](docs/screens/pace.png)

If a number has a `~` in front and the bar turns gray, the data is more than 30 minutes old. `N/A` means there's no data yet.

## Two assistants

![Both side by side, then one of them with its whole meter, then the arrow that goes back](docs/screens/views.png)

With both apps open, the bar rests with the two side by side. Tap one to see its whole meter, and tap the arrow to go back to the two. Your choice is remembered.

When one of them starts working or asks for something, the bar shows that one, and goes back to what you had chosen when it's over. If you tap the arrow while it works, the two stay until the task ends. Only a request or a call comes before that.

With only one app open, you see just that one, without the arrow.

Side by side you see only the 5h limits. If a week is almost over its limit, you'll see it when you open that assistant.

## Gestures

![Where to tap, swipe and hold](docs/screens/gestures.png)

| Do this | And this happens |
|---|---|
| Tap one of the two assistants | Shows its whole meter |
| Tap the arrow | Goes back to the two |
| Tap the meter | Opens the app of the assistant on screen |
| Hold the meter | Fetches fresh numbers now |
| Tap or swipe the 7d area | Switches between weekly use and context |
| Tap or swipe the right corner | Next page: time, date, forecast |
| Hold the right corner for a second | Shows or hides the [call button](#voice-calls) and the gear |
| Tap the gear | Opens the [settings](#settings). Tap it again to close them |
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

## While it works

![It works, it asks for permission, it says it is done, and the bar goes back to rest](docs/screens/approve.png)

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

Claude's color is orange and ChatGPT's is green, so you can tell them apart out of the corner of your eye.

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

![Hold the corner to get the call button, then mute or hang up during the call](docs/screens/call.png)

To call Claude, hold the right corner for a second until you see the button with five bars, and tap it. It brings the Claude app to the front and calls from the conversation that's open in the Code tab. The button stays there until you hold it for a second again.

During a call in the Code tab, the bar says **On call**, and the right corner has two buttons: one mutes the microphone, the other, where the call button was, ends the call. They show up for calls you start in the app too, and when the call is over the corner goes back to what it was showing. Muting in Claude shows on the bar too, and it only mutes the call, not your Mac.

The Claude app has no command for this, so the bar presses Claude's own buttons, and macOS requires the Accessibility permission for that. While the call button is showing, the app asks Claude to keep its buttons ready, so the call starts sooner, in about 3 seconds; hidden, it doesn't. Until you allow it the buttons are gray, and the first tap explains it. If an update of Claude renames its buttons, a tap just opens Claude.

The buttons ignore taps for 0.7 seconds after a call starts or ends, so a double tap doesn't hang up.

## Settings

![Hold the corner, tap the gear, and the settings take the place of the limits](docs/screens/settings.png)

Hold the right corner for a second and tap the gear. The settings take the place of the limits:

| Setting | What it does |
|---|---|
| **Font** | SF Mono or SF Sans |
| **Temp** | °C or °F |
| **Time** | 24h or 12h |
| **Autostart** | Starts the app when you log in |
| **About** | The version, the check for updates (it asks GitHub only when you tap it) and links. Slide for the rest |
| **Quit** | Hold it for a second |

Tap the gear again to close them.

![The meter in SF Mono and in SF Sans](docs/screens/fonts.png)

### The icon in the menu bar

At the top of the screen there's a small usage bar icon too. It brings the bar back if you closed it, quits the app and, if you didn't allow the location, lets you choose the city for the weather.

## Permissions

| What | Why | Do you need it? |
|---|---|---|
| Location | Local temperature and forecast. macOS asks the first time | No. Say no and you can choose a city instead, or skip it and see only the time and date |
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

## Privacy

- **Your sign-ins aren't touched.** Claude's numbers come from Claude Code's own `/usage` command, and Codex's from its local app server. Checking them doesn't use up your limit.
- **Your conversations stay put.** The hooks send the bar the name of the tool, the session's ID, how many tokens are in use and a short fingerprint of the request. Not your prompts, not your code. It all goes through a local socket only your user can open.
- **Voice calls aren't listened to.** The bar sees that Claude is using the microphone, not what it hears. In Claude's window it looks only for the call, microphone and end buttons. Without the permission, it looks for the call's mark in the recent conversation files on your Mac, and keeps none of the text.
- **Weather** sends your location to [Open-Meteo](https://open-meteo.com), rounded to about 11 km. If you choose a city instead, it gets what you type in the search, and first the city of your Mac's time zone, to suggest it.

## Uninstall

```bash
./scripts/uninstall.sh --dry-run   # just shows what it would remove
./scripts/uninstall.sh
```

Your original Touch Bar settings come back, and the hooks, the status line and the app go away. Node.js and your sign-ins stay.

## Working on it

```bash
node --test test/*.test.mjs
swiftc $(ls app/Sources/*.swift | grep -v main.swift) docs/make-screens/main.swift -o /tmp/screens && /tmp/screens docs/screens -AppleLanguages '(en)' -AppleLocale en_GB   # the pictures here
for t in activity call city menu pair; do swiftc $(ls app/Sources/*.swift | grep -v main.swift) test/$t/main.swift -o /tmp/$t-test && /tmp/$t-test; done
./scripts/build-app.sh
```

The app is in `app/Sources`, the part that fetches the numbers is `ai-quota.mjs` and `lib`, and the hook is `scripts/approve-hook.mjs`. See [CONTRIBUTING](CONTRIBUTING.md) before sending a pull request.

## Credits

Thanks to [Genesius001](https://github.com/Genesius001) and everyone who contributed to the [original](https://github.com/Genesius001/touchbar-layers). [MIT license](LICENSE), same as theirs.

The MacBook in the video is based on [Macbook Pro 13 inch 2020](https://sketchfab.com/3d-models/macbook-pro-13-inch-2020-efab224280fd4c3993c808107f7c0b38) by [timblewee](https://sketchfab.com/timblewee), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The lighting, the animation and the bar's picture were added.

Not affiliated with Apple, Anthropic or OpenAI. Claude, ChatGPT, Codex and Touch Bar belong to their owners.
