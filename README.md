# BloBnot

A friendly notebook for your ideas and everyday tasks. Every note is a plain Markdown
(`.md`) file; jot down a thought in seconds, keep running to-dos in Hot tasks, and see how
your notes connect in an Obsidian-style link graph. Free, for Windows, Android and Linux.

Your notes are plain `.md` files in a folder you choose. No database, no lock-in — point
the vault at a Google Drive folder and the same notes follow you across devices. Data
lives outside the app folder, so it survives updates.

## Features

- **Plain Markdown vault** — every note is a `.md` file on disk; pick any folder as your vault.
- **Knowledge graph** — force-directed graph of your notes. `[[wiki links]]` become edges;
  names that would overlap show under the pointer. Drag, search, click to open.
- **Wiki links** — `[[Note]]`, `[[Note|alias]]` and `[[Note#Heading]]`, with `[[` autocomplete
  and a link picker. Renaming a note auto-updates every link to it.
- **Live preview editor** — you write in formatted text: headings are larger, and `**`,
  `##`, `[[ ]]` and backticks stay hidden except on the line you are editing. A formatting
  toolbar, images, and paste-a-screenshot into a note. Text and preview can stand side by side,
  and the focus mode leaves only the note on the screen.
- **Boards** — notes and texts as cards with arrows between them, in the open
  [JSON Canvas](https://jsoncanvas.org) format; saved as a picture or a file from the ⋯ menu.
- **Picks up where you left off** — the window reopens at the same size and place, with the
  same notes open as tabs.
- **Folders** — in the list of notes: open, rename, delete and colour them. Pinned notes stay on
  top, those opened last are a click away, and the search over the list takes words or a `#tag`.
- **Search everywhere** — `Ctrl+P` looks through titles and texts of all notes; `Ctrl+F` finds
  and replaces inside the open note.
- **Nothing is lost** — a deleted note goes to the trash and can be put back; if a note was
  changed on two computers at once, the other version is kept beside it.
- **English, Russian and Ukrainian** interface, chosen in Settings.
- **Tag glyphs** — map a `#tag` or a note to an icon, shown as a medallion in the list,
  graph and dashboard.
- **Hot tasks** — a quick list of running to-dos with
  *In progress* and *Done* columns. Tap a task to strike it through and stamp the time;
  tap a done one to bring it back. Done tasks move to an archive after 30 days. Stored as
  a plain checklist in `_hot/tasks.md`, so it syncs with the vault like any note.
- **Fields and Table** — give a note fields in a `---` block at the top (`manager: Oleg`,
  `status: needs fixes`, `score: 4`) and the Table view lists every such note as a row:
  sort by any column, search, filter by folder or by a value, and edit a value right in
  its cell. The same front-matter format Obsidian uses, so the fields travel with the file.
- **Dashboard** — card overview with stats, an activity heatmap and an interactive calendar.
- **Calculator** — the classic keypad (memory, %, x², √, 1/x) plus offline converters for
  length, weight, temperature, area, volume, speed, time and data. *Insert into note* puts
  the result at the cursor.
- **Reminders** — per-note, inline `{{remind:}}` tags, and standalone calendar events.
- **Attachments** — files live in `attachments/` next to your notes.
- **Light and dark** — as the system is, or as you choose.
- **Phone layout** — on Android the notes are Keep-style cards with search, pinned notes on
  top and a **+** for a quick note; a note opens full screen with a back arrow, and the app
  re-reads the vault when you come back to it, so changes from the PC show up on their own.
- **Local lock** — optional salted-SHA-256 password on launch.
- **AI access** — an [MCP server](mcp/) so Claude can read and write the same vault.

## Keyboard

| Keys | What it does |
| --- | --- |
| `Ctrl+P` | Search all notes |
| `Ctrl+N` | New note |
| `Ctrl+E` | Read / write |
| `Ctrl+.` | Focus mode: only the note, `Esc` leaves it |
| `Ctrl+F` | Find and replace in the note |
| `Ctrl+K` | Link to another note |
| `F11` | Full screen |
| `Ctrl+W`, `Ctrl+Tab` | Close the note, next open note |
| `Ctrl+R` | Read the notes from disk again |

## Install

Everything is on the [Releases page](https://github.com/nazarenko87-cloud/BloBnot/releases).

### Windows

Download `BloBnot-<version>-setup.exe` and run it. It installs for the current user, so
there is no admin prompt, and it adds a Start Menu entry and a proper uninstaller. The
setup also offers the optional **MCP server** and can connect it to Claude Desktop for
you — see below.

Prefer no installer? `BloBnot-<version>-windows-portable.zip` has the same program:
unpack it and run `blobnot.exe`. It needs Microsoft Edge WebView2, which Windows 11 has and
the setup adds where it is missing.

On first launch it asks for a vault folder. Pick any folder, empty is fine; your notes
live there from then on. A folder that already has notes is packed into one `.zip` in the
downloads folder before version 3 opens it for the first time.

Coming from 2.x: the setup goes over it, and the vault, the password and the settings stay.
The files of the vault have the same format, so 2.x can still open them.

### Android

Download the `.apk` and allow installing from an unknown source, since the build is not
distributed through Play. On first launch, pick a vault folder through the system folder
chooser — including a Google Drive folder, which is how the same notes reach your phone.

### Linux

On Ubuntu or Debian, download `BloBnot-<version>-amd64.deb` and install it:

```bash
sudo apt install ./BloBnot-<version>-amd64.deb
```

BloBnot then appears in the app menu. On any other distribution, use
`BloBnot-<version>-x86_64.AppImage`: make it executable (`chmod +x`) and run it.

#### Syncing the vault with Google Drive (rclone)

GNOME's built-in Google Drive integration shows files under internal IDs instead of
their names, so BloBnot cannot use it as a vault. Instead, keep the vault in an ordinary
local folder and let [rclone](https://rclone.org) sync it with Drive both ways:

```bash
sudo apt install rclone
blobnot-sync-setup
```

`blobnot-sync-setup` comes with the .deb (AppImage users can download it from the
release). It asks you to sign in to Google once, copies the vault to `~/BloBnot-Vault`,
and from then on syncs every 5 minutes in the background. Open `~/BloBnot-Vault` in
BloBnot as your vault.

- Different Drive folder or local folder: `blobnot-sync-setup --remote gdrive:My/Vault --local ~/Notes`
- Sync right now: `blobnot-sync-setup --run` · see what it did: `blobnot-sync-setup --status`
- Stop syncing (files stay): `blobnot-sync-setup --uninstall`

Needs rclone 1.58 or newer. With 1.66+, if the same note changed on two devices between
syncs, the newer version wins and the other is kept as a conflict copy — nothing is lost.

### Build from source

Needs [Rust](https://rustup.rs) and Node 24. Linux builds also need `libwebkit2gtk-4.1-dev
libgtk-3-dev librsvg2-dev patchelf`, Android builds a JDK 17, `ANDROID_HOME` and `NDK_HOME`.

```bash
cd app && npm ci
npx tauri build --no-bundle                        # target/release/blobnot
npx tauri build --bundles appimage                 # Linux, then from the root:
linux/packaging/build-packages.sh 3.0.0 dist       #   .deb and AppImage
npx tauri android build --apk --target aarch64     # a trial that stands beside the real one
BLOBNOT_RELEASE=1 npx tauri android build --apk --target aarch64   # the one that replaces 2.x
```

Android takes an update only when it is signed with the same key, here the debug key of the PC
that built it.

## MCP server (optional)

[`mcp/`](mcp/) contains an MCP server that gives an AI assistant access to your vault:
searching notes, writing new ones, and setting reminders — all in the same files the app
uses. It is entirely optional; the app does not need it and never talks to it.

The easiest way to get it is the Windows installer — tick **MCP server** during setup,
and optionally **Connect the MCP server to Claude Desktop**, which writes the config
entry for you. The bundled build carries its own Node runtime, so nothing else is needed.

From source instead:

```bash
cd mcp
npm install
claude mcp add blobnot -- node "<full path>/mcp/src/index.js"
```

See [mcp/README.md](mcp/README.md) for the tool list, manual Claude Desktop setup, and
how the server and app share one vault safely.

## Releases

Pushing a version tag builds and publishes everything through
[GitHub Actions](.github/workflows/release.yml) — the installer, the portable zip and
the Linux packages, attached to a draft release:

```bash
git tag v3.0.0
git push origin v3.0.0
```

The APK is built there only when the secret `ANDROID_KEYSTORE` holds the keystore in base64.
Otherwise add the one from your PC to the draft.

To build the installer locally you need [Inno Setup 6](https://jrsoftware.org/isdl.php):

```bash
cd app && npx tauri build --no-bundle && cd ..
cd mcp && npm run build:exe && cd ..   # optional MCP component
iscc /DAppVersion=3.0.0 installer/blobnot.iss
```

## How it works

Notes are files; everything else is derived. Links and tags are parsed from note text on
the fly — the graph is never stored separately. Per-vault state (`settings.json`,
`reminders.json`, `pinned.json`, `glyphs.json`, `calendar_events.json`) sits next to the
notes so it travels with the vault; only the path of the last opened vault is kept in
`~/.bloknot/settings.json`.

The core in `crates/core` knows nothing of windows: a PC gives it a folder on the disk, and
Android a folder of the Storage Access Framework, so a vault can live in a cloud-synced folder.
The window is Tauri 2 with pages in TypeScript, in `app`. The key of every text is the English
one, the translations are in `app/src/strings`.

## Tests

```bash
cargo test                                      # core and program, after `npm run build` in app
cd app && node --test 'tests/unit/*.test.ts'    # pages without a window
cd mcp && npm test                              # MCP server
```

`app/tests/all.sh <blobnot.exe>` drives the real window on Windows. Run it from an empty folder:
it makes its own notes there. `BLOBNOT_HOME` and `BLOBNOT_DOWNLOADS` keep a trial away from
your settings and downloads.
