<p align="center">
  <img src="design/logo.png" width="128" alt="Order My Finder icon" />
</p>

<h1 align="center">Order My Finder</h1>

<p align="center">
  Sorts the loose files on your Mac into the folders you already have.<br/>
  It learns your order instead of imposing one, and every move can be undone.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-blue?logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-6-orange?logo=swift" alt="Swift 6 toolchain" />
  <img src="https://img.shields.io/badge/dependencies-zero-brightgreen" alt="Zero dependencies" />
  <img src="https://img.shields.io/badge/license-MIT-lightgrey" alt="MIT" />
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/plan-dark.png" />
    <img src="docs/plan.png" width="820" alt="The plan: every loose file with the folder it belongs in and the reason" />
  </picture>
</p>

Most tidying tools sort by type: images here, PDFs there. That is not how people file
things. If you have a `Bocconi` folder with `Mathematics` and `Exams` inside it, a loose
`maths_exam.pdf` belongs there, not in a folder called "PDFs".

**Order My Finder** reads the folders you already keep, works out what each one is
about, and proposes a place for everything lying loose on your Desktop and in your
Downloads. You see the plan, with a reason for every line, before anything moves.

## What it does

- 🗂 **Files things where similar things already live.** Loose files and loose folders
  both. A file torn between two subfolders is offered their parent, with less confidence.
- 🧠 **Learns from you.** Send an item somewhere else once and that decision is
  remembered; similar items follow it next time.
- ❓ **Does not guess.** When nothing on disk says where an item goes, it waits in
  *To decide* instead of being moved.
- 👯 **Finds real duplicates.** Byte for byte, never by name: `AOS.pdf` and `AOS 2.pdf`
  are two documents unless every byte matches. Whole folders are compared too.
- 📁 **Tidies inside a folder.** Loose files go into the subfolders it has; three or
  more files that share a word get a subfolder named after it.
- 🔁 **Habits.** Decide once what happens to screenshots, screen recordings and
  installers.
- ↩️ **Undo.** One button puts every file of the last run back where it was.

<p align="center">
  <img src="docs/decide.png" width="410" alt="To decide: questions asked once, and items waiting for a folder" />
  &nbsp;
  <img src="docs/inside.png" width="410" alt="Inside a folder: files gathered into new subfolders" />
</p>
<p align="center">
  <img src="docs/duplicates.png" width="410" alt="Duplicates: loose copies of files and folders you already have" />
</p>
<p align="center"><em>These pictures are the app's own screens, drawn by <code>make screens</code> over a made-up desktop: the one the tests use.</em></p>

## How it decides

Every file you have already filed is an example of "something like this lives here".

1. **A profile for each folder.** Its name, the names and the text of the files in it,
   and, at half weight, what its subfolders hold. Words are compared whole and by their
   beginnings, so `macro` meets `Macroeconomics` and `math` meets `Mathematics`.
2. **Rare words count more.** Features are weighted by how few folders have them
   (TF-IDF). Your own name, which is on half your files, is ignored.
3. **Nearest folder wins, if it wins clearly.** An item is scored against every folder:
   half on the folder's profile, half on its name or on the single most similar file in
   it. The best score has to clear a threshold and beat the runner-up by a margin.
   Otherwise the item goes to *To decide*.
4. **What you decide outranks the model.** Corrections are stored as examples and
   matched first.
5. **Related words, weakly.** On a Mac the app also asks the word embeddings that ship
   with macOS (NaturalLanguage, English and Italian) for words close in meaning. They
   only add weak evidence: enough to suggest a folder, rarely enough to move a file.

The text inside plain-text files, PDFs and word-processor documents is read so that a
file can be placed by what it says, not only by what it is called. That is how
`.Rhistory` finds the R project it was written for.

Everything runs on your Mac. There is no account, no server and no network access.

## Run it

You need macOS 13 or later and Xcode 16 or later (or its command-line tools).

```bash
git clone https://github.com/aalemoro/order-my-finder.git
cd order-my-finder
make run
```

`make run` builds the app, wraps it into `build/Order My Finder.app` and opens it.

On first launch:

1. Tick the places to tidy (Desktop and Downloads are suggested). macOS asks once for
   permission to read each of them.
2. Tick your main folders: the ones you already organise things into. Folders that
   already have folders inside them are ticked for you.
3. Read the plan. Untick what you disagree with, or use the `…` on a row to send an
   item somewhere else. Then press **Tidy**.

**Try it on a copy of a folder first.** This is an early version.

| Command | What it does |
| --- | --- |
| `make run` | Build the app and open it |
| `make app` | Build `build/Order My Finder.app` without opening it |
| `make test` | Run the tests |
| `make screens` | Redraw the pictures in `docs/` (needs `pip install pillow`) |
| `make icon` | Redraw the icon (needs `pip install playwright pillow`) |
| `make clean` | Remove build products |

## From the command line

The same engine is available as `omf`, on macOS and Linux.

```bash
swift build -c release
.build/release/omf help
```

| Command | What it does |
| --- | --- |
| `omf setup --inbox DIR … --into DIR …` | Remember which places are messy (`--inbox`) and which folders are yours (`--into`). `--ignore-word WORD` adds a word to ignore. |
| `omf plan` | Show what would happen. Changes nothing. `--json` prints the plan as JSON. |
| `omf apply --yes` | Carry out the plan. Without `--yes` it only prints it. `--min-confidence medium` also applies the moves it is fairly sure of. |
| `omf undo` | Put back everything the last `apply` did. |
| `omf duplicates` | List loose files and folders that are copies of something else. |
| `omf inside FOLDER` | Plan the inside of one folder. Add `--yes` to apply. |
| `omf learn ITEM FOLDER` | Remember that `ITEM` belongs in `FOLDER`. |
| `omf habit KIND trash\|leave\|move:FOLDER` | Set a habit for `screenshot`, `screenRecording` or `installer`. |

A first run on a copy:

```bash
omf setup --inbox ~/Scratch/Desktop --into ~/Scratch/Desktop/University --into ~/Scratch/Desktop/Work
omf plan
omf apply --yes
omf undo
```

The app and `omf` share their settings, memory and undo journal
(`~/Library/Application Support/OrderMyFinder` on macOS).
`omf` reads the text of plain-text files only; PDFs, documents and related words
are the app's.

## Safety

- **Nothing is deleted.** Removed items go to the Trash and can be put back.
- **Nothing is overwritten.** If the destination already has a file with that name, the
  incoming one becomes `name 2.ext`.
- **Projects stay in one piece.** A git repository, an Xcode project, an app or a
  package is moved whole or not at all, and nothing inside it is read or rearranged.
- **Files inside your folders are never offered as duplicates to remove.** Only loose
  copies are.
- **Unfinished downloads and system files are left alone.**
- **Nothing is downloaded from iCloud.** A file that is only in the cloud is sorted by
  its name; its content is not read and it is never called a duplicate.
- **Keeping tidy automatically is off by default.** When on, it only files moves the
  model is sure of, only for files untouched for ten minutes, and never trashes anything.

## Where it stands

Version 0.1. What has been checked, and what has not:

- ✅ 48 tests pass on macOS 15 and on Linux. They cover sorting, duplicates, applying,
  undoing and tidying inside a folder, on a synthetic desktop of about ninety files.
- ✅ The app builds on macOS 15 and its screens are drawn in CI from the real views.
- ⚠️ The thresholds were tuned on that one synthetic desktop. Real folders will show
  cases it gets wrong; that is what *To decide* and corrections are for.
- ⚠️ Reading PDFs and related words have not been measured on real folders yet.
- ⚠️ The app is not sandboxed, not notarised and not on the Mac App Store. `make app`
  signs it for your own Mac only.
- ⚠️ English interface only.

Next: an evaluation on real folder structures, a sandboxed build for the App Store,
an Italian interface.

## Development

```bash
swift build        # engine, omf and (on macOS) the app
swift test         # 48 tests
```

- `Sources/OrderMyFinderCore`: the engine. No dependencies, no UI, builds on Linux.
- `Sources/omf`: the command line.
- `Sources/OrderMyFinderApp`: the SwiftUI app (macOS only).
- `Tests/OrderMyFinderCoreTests/Fixtures/messy-desktop.json`: the synthetic desktop.
  The files are empty stand-ins and the person it belongs to does not exist.
- `design/`: the icon and the script that draws it.

## License

MIT. See [LICENSE](LICENSE).

Built with AI assistance.
