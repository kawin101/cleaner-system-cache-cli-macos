# Cleaner System Cache CLI for macOS

A small tool that helps you free up disk space on your Mac.

It removes cache files made by developer tools like Xcode, the iOS Simulator,
Android Studio, Gradle, Flutter, CocoaPods, npm, Homebrew, VS Code, and Chrome.
These files can grow to many gigabytes over time. The tools make them again
when they need them, so it is usually safe to remove them.

This project is free and open source. Anyone can use it, change it, and share it.

---

## Disclaimer (please read)

**Use this tool at your own risk.**

- This tool deletes files on your computer. Deleted files cannot be brought back.
- The software is given "as is", with no promise that it works or that it is safe
  for your computer.
- The author is **not responsible** for any problem, data loss, broken project,
  or damage of any kind that may happen when you use this tool.
- By using this tool, you agree that you accept all risks yourself.

Good habits before you clean:

1. Back up your important work (for example, with Time Machine).
2. Try **practice mode** first (`--dry-run`). It shows what would happen and
   deletes nothing.
3. Read the list of items below so you know what will be removed.

---

## What it can clean

| #  | Item                   | What it is                                                  |
|----|------------------------|-------------------------------------------------------------|
| 1  | Unused simulators      | Simulators that no longer work (`xcrun simctl delete unavailable`) |
| 2  | Xcode build files      | `~/Library/Developer/Xcode/DerivedData`                     |
| 3  | Xcode app archives     | `~/Library/Developer/Xcode/Archives` (also holds crash report data) |
| 4  | iPhone support files   | `~/Library/Developer/Xcode/*DeviceSupport`                  |
| 5  | Simulator cache        | `~/Library/Developer/CoreSimulator/Caches`                  |
| 6  | Xcode cache            | `~/Library/Caches/com.apple.dt.Xcode`                       |
| 7  | Xcode device leftovers | Big temp files Xcode leaves after reading your iPhone       |
| 8  | CocoaPods cache        | `pod cache clean --all`                                     |
| 9  | Gradle cache           | `~/.gradle/caches`, `~/.gradle/daemon`                      |
| 10 | Gradle downloads       | `~/.gradle/wrapper/dists`                                   |
| 11 | Dart helper cache      | `~/.dartServer/.analysis-driver`                            |
| 12 | Flutter package cache  | `flutter pub cache clean --force`                           |
| 13 | Flutter project builds | Runs `flutter clean` in each Flutter project it finds       |
| 14 | Android Studio cache   | `~/Library/Caches/Google/AndroidStudio*`                    |
| 15 | VS Code cache          | VS Code cache folders (your settings and extensions stay)   |
| 16 | Chrome cache           | `~/Library/Caches/Google/Chrome` (your logins and bookmarks stay) |
| 17 | npm cache              | `npm cache clean --force`                                   |
| 18 | Homebrew leftovers     | `brew cleanup -s`                                           |

Your apps, your code, and your settings are not removed. Only cache files are removed.

---

## Requirements

- macOS
- The Terminal app
- Nothing else to install. It works with the `bash` that comes with macOS.

Some items need a tool to be installed (for example, `flutter`, `pod`, `npm`,
or `brew`). If a tool is not installed, that item is skipped.

---

## Install

Download the project:

```bash
git clone https://github.com/kawin101/cleaner-system-cache-cli-macos.git
cd cleaner-system-cache-cli-macos
```

Allow the script to run:

```bash
chmod +x clear-cache.sh
```

---

## How to use

Open the menu (use the arrow keys to move, Enter to select):

```bash
./clear-cache.sh
```

Other ways to run it:

```bash
./clear-cache.sh --select        # Choose what to clean from a list
./clear-cache.sh --all           # Clean everything (it asks you first)
./clear-cache.sh --only 2,4,6    # Clean only these item numbers
./clear-cache.sh --list          # Show what can be cleaned and how big it is
./clear-cache.sh --scan          # Find the biggest folders on your Mac
./clear-cache.sh --logs          # Show saved log files
```

Options:

| Option             | What it does                                                    |
|--------------------|-----------------------------------------------------------------|
| `-n`, `--dry-run`  | Practice mode. Shows what would happen, but deletes nothing.    |
| `-d`, `--dir PATH` | Where to look for Flutter projects (default: `~/Desktop`). You can use it more than once. |
| `-y`, `--yes`      | Do not ask before cleaning.                                     |
| `-v`, `--version`  | Show the version.                                               |
| `-h`, `--help`     | Show help.                                                      |

Examples:

```bash
# See what would be cleaned, without deleting anything
./clear-cache.sh --all --dry-run

# Clean only Xcode build files and Gradle cache
./clear-cache.sh --only 2,9

# Run flutter clean in all projects inside ~/Projects
./clear-cache.sh --only 13 --dir ~/Projects
```

### Keys in the checklist screen

| Key          | Action                         |
|--------------|--------------------------------|
| Up / Down    | Move                           |
| Space        | Pick or unpick an item         |
| A            | Pick all                       |
| N            | Pick none                      |
| G            | Pick the whole group           |
| P            | Turn practice mode on or off   |
| Enter        | Start cleaning                 |
| Q            | Go back                        |

---

## Safety features

- **Asks first.** It shows the total size and asks before it deletes anything
  (unless you use `--yes`).
- **Practice mode.** `--dry-run` lets you see the result with no changes.
- **Home folder only.** It refuses to delete anything outside your home folder.
- **Checks open apps.** It skips an item if the app that uses it is still open
  (for example, VS Code, Chrome, Android Studio, or the Simulator).
- **Logs.** Every run is saved with timestamps to `~/Library/Logs/clear-cache/`.
  The newest 50 logs are kept.

---

## After cleaning

- If you cleaned Flutter items, run `flutter pub get` in your project before you
  build again.
- The first build after cleaning can be slower. This is normal, because the tools
  need to make their cache files again.
- Restart your Mac so the Storage page in System Settings shows the new numbers.

---

## Contributing

Bug reports and pull requests are welcome. Please open an issue on GitHub if
something does not work as expected.

---

## License

This project uses the [MIT License](LICENSE). You are free to use, copy, change,
and share it. The software comes with no warranty.
