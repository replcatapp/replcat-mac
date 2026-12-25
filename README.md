<p align="center">
  <img src="Replcat/Assets.xcassets/AppIcon.appiconset/Replcat-256.png" width="128" height="128" alt="Replcat app icon" />
</p>

<h1 align="center">Replcat</h1>

<p align="center"><strong>Open-source native Mac workspace for app strings</strong><br/>Export to every platform, sync with Git, optional local Ollama—not a hosted AI CMS.</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#features">Features</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#alternatives">Alternatives</a> ·
  <a href="docs/CONTRIBUTING.md">Contributing</a>
</p>

---

## About

**Replcat** is a native **macOS** app for managing app strings in one workspace and exporting to each platform’s format:

| Platform    | Export        | Notes |
| ----------- | ------------- | ----- |
| Android     | `strings.xml` | Flat resource names (`group_key`) |
| iOS         | `.strings`    | Dot-separated keys |
| Web / React | JSON          | Nested objects per group; locale files like `en.json` |
| Flutter     | ARB           | Flat keys (`group_key`), `app_<locale>.arb` for `gen-l10n` ([extensions & plurals plan](docs/FLUTTER_EXTENSIONS_AND_PLURALS.md)) |

You work in your **default language**, track progress per key, optionally **translate with local [Ollama](https://ollama.com)** (app-wide, temperature 0), and **sync via Git** when you collaborate. Data stays on your Mac—Core Data plus per-workspace files under `~/Documents/Replcat/Workspaces/`.

**Alpha · macOS only.** Early release: main workflows are in place, but UX, edge cases, and file formats will still change. Everything ships from this SwiftUI repo today; Windows/Linux clients are not in progress.

| Stage     | Status               |
| --------- | -------------------- |
| **Now**   | Alpha (you are here) |
| **Next**  | Beta                 |
| **Later** | Stable 1.0           |

**Early testers welcome:** [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) · [Issues](https://github.com/replcatapp/replcat-mac/issues) · [Help wanted](.github/ISSUE_TEMPLATE/help_wanted.md)

---

## Screenshots {#screenshots}

<p align="center"><em>Create a workspace — name, description, default language</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/01-create-workspace-screen.png" width="88%" alt="Create workspace screen" />
</p>

<p align="center"><em>Apps — Android, iOS, and web targets in one workspace</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/02-apps-screen.png" width="88%" alt="Workspace apps list" />
</p>

<p align="center"><em>Dashboard — coverage, counts, Git and Translation AI status</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/09-dashboard.png" width="88%" alt="Workspace dashboard" />
</p>

<p align="center"><em>Languages — active locales and default source language</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/03-languages.png" width="88%" alt="Workspace languages" />
</p>

<p align="center"><em>Translations — nested groups and keys with progress</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/04-translations-list.png" width="88%" alt="Translation groups and keys" />
</p>

<p align="center"><em>Search — find keys across the workspace</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/06-search-keys.png" width="88%" alt="Search translation keys" />
</p>

<p align="center"><em>AI translate — proposals with history for a key</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/05-ai-translation-with-history.png" width="88%" alt="AI translation with history" />
</p>

<p align="center"><em>Per-app — include, exclude, and override strings per target</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/12-per-app-translation-customization.png" width="88%" alt="Per-app translation customization" />
</p>

<p align="center"><em>Version control — Git snapshots, sync, and push</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/10-version-control.png" width="88%" alt="Workspace version control" />
</p>

<p align="center"><em>Translation AI — Ollama and cloud providers in Settings</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/07-setup-ai-translation.png" width="88%" alt="Setup Translation AI" />
</p>

<p align="center"><em>Workspace settings — rename, backup export, and delete</em></p>
<p align="center">
  <img src=".github/screenshots/beta-2026-12/11-settings.png" width="88%" alt="Workspace settings" />
</p>

<p align="center"><sub>Full set: <a href=".github/screenshots/beta-2026-12/">beta-2026-12</a> · also on <a href="https://replcatapp.github.io/#screenshots">replcatapp.github.io</a></sub></p>

---

## Features {#features}

- **Workspaces** — create, import, backup (`.replcat.json`), rename in Settings
- **Apps** — multiple targets per workspace; platform-aware export
- **Languages** — catalog + active locales; default drives AI source
- **Translations** — nested groups, keys, completion per key, search
- **Per-app** — exclude keys from an app; override strings when needed
- **Export** — XML, `.strings`, and nested JSON (per app, per language)
- **Version control** — init repo, commit snapshots, sync from remote (ID merge), push
- **AI translate** — Ollama or cloud APIs from **Replcat → Settings → Translation AI**; fill missing or bulk-translate groups

**Roadmap toward beta:** harden core flows, more AI providers, review/conflict UX, shared constants—not Windows yet.

### JSON export shape

Translation **groups** become nested JSON objects; each **key** is a leaf string. That matches how i18next-style React projects expect locale files on disk.

Sometimes a key shares a path with children—for example a `delete` string at the workspace root and a `delete` **group** with keys like `account`. JSON cannot store both a string and an object on the same key, so Replcat keeps the parent string on an empty property inside the object. **Import** reads that empty key back as the parent path (round-trip safe):

```json
{
  "delete": {
    "": "Delete",
    "account": "Delete account",
    "account_warning": "This action is permanent and cannot be undone."
  }
}
```

XML and `.strings` still reject true name collisions (duplicate flattened output names). JSON allows the pattern above.

For export/import call chains, escaping, canonical placeholders (`%1$s` in workspace → `%1$@` in `.strings` on export), and override/AI guidance, see [docs/EXPORT_FORMATS.md](docs/EXPORT_FORMATS.md).

---

## Alternatives {#alternatives}

| Tool                                                                                              | Replcat difference                                   |
| ------------------------------------------------------------------------------------------------- | ---------------------------------------------------- |
| [Lokalise](https://lokalise.com/), [Phrase](https://phrase.com/), [Crowdin](https://crowdin.com/) | No required SaaS; native Mac; Git-friendly snapshots |
| [POEditor](https://poeditor.com/), [Locize](https://locize.com/)                                  | Offline desk app; multi-platform export in one place |
| Spreadsheets                                                                                      | Structure, exports, VCS, optional local AI           |
| Xcode String Catalogs alone                                                                       | Same workspace covers Android & web                  |
| [Weblate](https://weblate.org/)                                                                   | Desktop UX; no server to host                        |

---

## Quick start {#quick-start}

```bash
git clone https://github.com/replcatapp/replcat-mac.git
cd replcat-mac
open Replcat.xcodeproj
```

Run the **Replcat** scheme (macOS). Requires **Xcode 26+** ([CI](.github/workflows/build.yaml)).

**Alpha DMG (no Xcode):** push a tag like `alpha-0.2.0` on `main` to publish a [GitHub Release](https://github.com/replcatapp/replcat-mac/releases) (legacy `pre-beta-*` tags still work in CI). Download the latest alpha build:

https://github.com/replcatapp/replcat-mac/releases/latest/download/replcat.dmg

Optional: install [Ollama](https://ollama.com), then enable **Translation AI** in app Settings.

If macOS blocks the downloaded app, run the one-liner from the [website install section](https://replcatapp.github.io/#open-replcat) or:

```bash
curl -fsSL https://raw.githubusercontent.com/replcatapp/replcat-mac/main/scripts/allow-replcat.sh | bash
```

---

## Architecture

```
SwiftUI → Use cases → Repositories → Core Data
                    ↘ Git + exports on disk
                    ↘ Ollama (optional)
```

---

<p align="center">
  <a href="https://github.com/replcatapp/replcat-mac/issues">Issues</a> ·
  <a href="docs/CONTRIBUTING.md">Contributing</a> ·
  <a href="https://replcatapp.github.io">Website</a> ·
  <a href="https://github.com/replcatapp">@replcatapp</a>
</p>

<p align="center"><sub>Change once, reflect everywhere.</sub></p>
