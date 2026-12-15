# Blockwise for Mac

A menu bar app for Blockwise: start, pause and stop your timer and see today's blocks without switching to a browser tab. It uses the same account and data as https://blockwise-three.vercel.app.

- **Menu bar timer:** shows `● 12:34  Studying` while a timer runs
- **Open from anywhere:** click the icon or press **⌃⌥B** (Control-Option-B)
- **Stopwatch or countdown:** 15, 25 or 50 minutes, or custom; a chime plays when it ends
- **Today at a glance:** total time, a color strip of today's blocks, and your top categories
- **Stays in sync** with the website, both ways

Requires macOS 13 (Ventura) or newer. Works on Apple Silicon and Intel Macs.

## Install

1. Download **Blockwise-mac.zip** from the repo's [Releases](https://github.com/cinnivex/blockwise/releases) page and double-click it to unzip.
2. Drag **Blockwise.app** into your **Applications** folder.
3. Open it. The first time, macOS will say it can't verify the developer, because this class project isn't signed with a paid Apple Developer ID. To allow it:
   - Click **Done** (not Move to Trash).
   - Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the Blockwise message. Confirm with your password.
   - You only need to do this once.
4. Click the bars icon in your menu bar and sign in with your Blockwise email and password. Don't have an account? Use **Create an account**.

To start it automatically, choose **••• → Open at login** in the popover.

## Build from source

Needs Xcode or the Command Line Tools (`xcode-select --install`).

```bash
./build.sh            # build/Blockwise.app (universal)
./build.sh --install  # also copy to /Applications and launch
./build.sh --zip      # also make build/Blockwise-mac.zip to share
swift run selfcheck   # checks for the time math and API decoding
```

During development you can point the app at a local copy of the website:

```bash
open --env BLOCKWISE_SITE=http://localhost:3000 /Applications/Blockwise.app
```

## How it works

The app signs in with Supabase (email and password), keeps the session in the macOS Keychain, and calls the website's API with that token:

| Endpoint | Purpose |
| --- | --- |
| `GET /api/v1/config` | Public sign-in settings |
| `GET /api/v1/state?from=&to=` | Running timer, categories, and the day's entries |
| `POST /api/v1/timer/start` | Start a stopwatch or countdown |
| `POST /api/v1/timer/stop` | Stop or pause (the session is saved) |

The timer rules live in one place on the server (`src/lib/timer/core.ts`), shared with the website. Row-level security means each account only ever sees its own data.
