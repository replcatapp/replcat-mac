# App translation export formats

Reference for how Replcat turns workspace keys into per-app, per-language files. Traced for [#42 — normalize format placeholders during localization export](https://github.com/replcatapp/replcat-mac/issues/42) (task 1: current behavior).

**Workspace backup** (`.replcat.json` from Settings) is a separate path: `ExportWorkspaceUsecase` → `WorkspaceSnapshotCodec`. It serializes Core Data as JSON and does not run platform string rendering. This document covers **app translation export** only.

---

## Entry points and call chain

| Step | Location | What happens |
| ---- | -------- | -------------- |
| UI | `AppDetailScreen` | User picks language + format; **Export preview** lists each `exportedKey` and value (copyable, matches the file). **Export** calls the use case, then `NSSavePanel` write. |
| DI | `TranslationContainerDI.exportAppTranslationsUsecase` | `ExportAppTranslationsUsecase(repo: trslnRepo)` |
| Use case | `ExportAppTranslationsUsecase.export(workspaceId:appId:lang:format:)` | Loads keys/groups/values, builds entries, validates paths, renders file text. |
| Import (inverse) | `AppTranslationImportSection` → `ImportAppTranslationsUsecase` | Parse → path normalize → placeholder canonicalize → review UI → `apply`. |

### `ExportAppTranslationsUsecase.export` pipeline

1. **Load** all translation keys and groups for the workspace.
2. **Filter keys** to those not in the key’s `excludedApps` list for the target `appId`.
3. **Load values** for those keys where `lang` matches the export language.
4. **Resolve effective string per key** (per-app override rules — see below).
5. **Drop** keys with no value or an empty string for that language.
6. **Path** each key: `AppTranslationPathing.fullPath` = ancestor group keys + key name (root’s default group is omitted from the path).
7. **Validate** uniqueness / JSON nesting rules (`validate(entries:format:)`).
8. **`valueForExport`** — `LocalizationFormatPlaceholder.render` per format, then format-specific escaping.
9. **Render** by format:
   - `renderXML` → `escapeAndroidXML` on each value
   - `renderAppleStrings` → `escapeAppleStrings` on keys and values
   - `renderJSON` → nested objects; optional `""` leaf when a string and child keys share a path
   - `renderARB` → JSON with `@@locale` and flat keys (Flutter)

`preview(...)` runs the same steps through `loadEntries` and returns per-row `exportedKey` / `exportedValue` for the app detail UI.

---

## Per-app value resolution

### Storage model

- `TranslationValueEntity` / `TranslationValueDTO`: one row per `(keyId, lang, appId)`.
- `appId == nil`: **shared default** for that key and language (all non-excluded apps).
- `appId == <UUID>`: **override** used only for that app and language.

Persistence: `WSTranslationValueLocalDataSource.upsert` / `deleteValueOverride`.

### At export time

In `ExportAppTranslationsUsecase.export`:

1. Start from all values with `appId == nil` for the language → `valueByKeyId`.
2. Overlay rows where `appId ==` exporting app → override wins.

Excluded keys never appear in the export file for that app.

### At edit time (overrides UI)

- `EditTranslationsScreen` + `PerAppOverridesSection`: per included app, per language override text.
- `EditTranslationsViewModel` keeps `overrideValues[appId][lang]`; on save calls `TranslationValueUsecase.save(..., appId:)` or `removeOverride`.
- Copy in UI notes overrides for when **wording or placeholder syntax** differs by platform — there is no separate “raw / don’t normalize” flag; the override string is stored and exported verbatim (same escaping as defaults).

### At import time

`ImportAppTranslationsUsecase.effectiveValue` uses the same default-then-override rule when building review rows. `apply` writes with `appId: nil` for the workspace default language, otherwise per selected app target.

Import **canonicalizes** placeholders after unescape (`canonicalizeImported`) so review UI and `apply` persist canonical `%s` / `%d` forms.

---

## Format-specific syntax and escaping

### Android `strings.xml` (`.xml`)

- **Key identity in file:** one flat `name` per entry — `AppTranslationPathing.androidResourceName` joins path segments with `_` and sanitizes characters.
- **Structure:** `<?xml …?><resources><string name="…">…</string></resources>`
- **Value escaping** (`escapeAndroidXML`), in order:
  - `&` → `&amp;`
  - `<` → `&lt;`
  - `>` → `&gt;`
  - `"` → `&quot;`
  - `'` → `\'` (required for Android string resources)
- **Placeholders:** passed through unchanged (e.g. `%1$s`, `%2$d`, `%%`).
- **Import:** regex on `<string name="…">`; `unescapeAndroidXML` reverses the above (including `\'` → `'`).

### Apple `.strings`

- **Key identity in file:** dot-separated path (`group.subgroup.key`), keys and values quoted.
- **Value escaping** (`escapeAppleStrings`):
  - `\` → `\\` (first)
  - `"` → `\"`
  - newline → `\n`
- **Placeholders:** passed through unchanged (e.g. `%1$@`, `%@`, `%d`, `%%`).
- **Import:** line regex; `unescapeAppleStrings` for `\n`, `\t`, `\"`, `\\`.
- **Plurals:** use **`.stringsdict`** export (separate file). Plain `.strings` export rejects stored plural JSON.

### Apple `.stringsdict`

- **When:** iOS apps with plural messages stored as canonical JSON in the workspace.
- **Shape:** XML plist from `PropertyListSerialization`; one top-level key per dot-path (same as `.strings`).
- **Plain strings:** omitted — export `.strings` for those keys separately.
- **Import:** plist → canonical plural JSON (`LocalizationPluralImport`).

### JSON

- **Shape:** nested objects matching group hierarchy; React apps use filenames like `en.json` (`TranslationExportFormat.suggestedFileName`).
- **Collisions:** if a leaf string and nested keys share a path, the parent string is stored under `""` inside the object (`AppTranslationPathing.jsonNodeValueKey`); import flattens `""` back to the parent path.
- **Escaping:** `JSONSerialization` on UTF-8 strings (standard JSON string escaping only).
- **Placeholders:** passed through unchanged (often `{{var}}` on web, or printf if authors use it).

### Flutter ARB (`.arb`)

- **When:** Flutter workspace apps export **ARB only** (for `flutter gen-l10n`). Filename: `app_<locale>.arb` (e.g. `app_en.arb`).
- **Key identity:** flat Dart-style ids — same rules as Android `name` (`androidResourceName`, e.g. `settings_profile_title`).
- **Structure:** JSON object with required `@@locale` plus one string field per message. Metadata keys (`@…`) are not emitted yet.
- **Escaping:** standard JSON string escaping via `JSONSerialization`.
- **Placeholders:** rendered like JSON (`%s`, `%d`, …). ICU `{count, plural, …}` and plural ARB objects are **not** supported yet — see [#43](https://github.com/replcatapp/replcat-mac/issues/43).
- **Import:** parses ARB JSON; skips `@@locale` and `@` metadata; **ICU plural strings** become canonical plural JSON.
- **Plurals / extensions:** design and roadmap — [FLUTTER_EXTENSIONS_AND_PLURALS.md](./FLUTTER_EXTENSIONS_AND_PLURALS.md).

---

## Canonical placeholder representation (#42 task 2)

Implementation: `LocalizationFormatPlaceholder.swift` (`canonicalize`, `parse`).

| Role | Rule |
| ---- | ---- |
| **Canonical storage target** | Android-style `printf` letters: `%n$s`, `%n$d`, `%n$f`, non-positional `%s` / `%d` / `%f`, literal `%%`. |
| **Apple → canonical** | `%n$@` and `%@` → string forms with `s`. |
| **Already Android-shaped** | `%n$s`, `%d`, etc. unchanged (idempotent). |
| **Integers** | `%i` normalizes to `%d`. |
| **Not converted** | `{name}`, `{{var}}`, HTML, width/precision (`%.2f`), unsupported letters (`%x`, `%c`, …). |
| **Literal `%`** | `%%` is one literal percent. A `%` not followed by a recognized specifier (and not a second `%`) stays in the text—e.g. `50% off` without a trailing argument letter. |
| **Trailing `%`** | `incompleteSpecifier` (no silent fix). |
| **Migration** | No bulk Core Data rewrite. New imports and exports normalize at the format boundary; existing rows keep prior text until edited or re-imported. |

Export calls `LocalizationFormatPlaceholder.render` in `ExportAppTranslationsUsecase.valueForExport` **before** markup escape:

| Export format | String arguments emitted |
| ------------- | ------------------------ |
| Android XML | `%1$s`, `%s` (canonical) |
| Apple `.strings` | `%1$@`, `%@` |
| JSON | canonical `s` / `d` / `f` (no `@` conversion) |

Malformed placeholders fail export as `AppTranslationExportError.invalidPlaceholder(keyPath:reason:)`, including the translation path (e.g. `settings › title`).

### Malformed / unsupported (export policy)

| Input | Result |
| ----- | ------ |
| Trailing `%` (`"50%"` at end) | `incompleteSpecifier` |
| Unsupported positional (`%1$x`) | `unsupportedSpecifier` |
| `50% off` mid-string | Literal `%`; export succeeds |
| `%%` | Literal percent in output |

---

## Authoring, overrides, and AI (#42)

**Default translation (all apps):** Use canonical printf placeholders—`%1$s` for the first string argument, `%2$d` for the second integer, `%%` for a literal percent. Curly/React-style `{{name}}` is fine in JSON-oriented copy and is not rewritten.

**Per-app overrides:** Still a full replacement string for that app and language. Overrides go through the same export `render` step as the shared default, so prefer canonical placeholders there too. Use overrides when the **sentence** differs by app, not to patch `%s` vs `%@`.

**AI translate:** `TranslationAIPromptBuilder` asks models to output canonical `%1$s` / `%1$d` / `%%` and to leave `{tokens}` and markup alone.

---

## Placeholder and format-string behavior (export)

| Concern | Behavior |
| ------- | -------- |
| Android `String.format` / `getString` | Stored `%1$s` / legacy `%1$@` → `%1$s` in XML. |
| Apple `String(format:)`, `NSString` | Stored `%1$s` / `%@` → `%1$@` / `%@` in `.strings`. |
| Positional order | Preserved literally; no reordering. |
| Literal percent | `%%` preserved if present in storage. |
| Non-printf templates (`{name}`, `{{x}}`) | Preserved; no special handling. |
| Per-app override | Full string replacement; same `render` + escape as default. |
| AI translate | Prompt targets canonical `%1$s`, `%1$d`, `%%`; preserves `{name}` / HTML. |

**Import** runs `LocalizationFormatPlaceholder.canonicalize` after parse/unescape. Apple `%@` in `.strings` imports is stored as `%s`. Failures use `AppTranslationImportError.invalidPlaceholder(keyPath:reason:)`.

---

## Validation errors (export)

Before rendering, `validate` may throw `AppTranslationExportError`:

- **Duplicate output identity** for the same format (path collision after flattening / dot paths / JSON segment join).
- **`invalidJSON`** only if `JSONSerialization` fails after tree build (not placeholder-related).

Malformed or unsupported placeholders fail export via `invalidPlaceholder(keyPath:reason:)`.

---

## Related files

| Area | File |
| ---- | ---- |
| Canonical placeholders | `Replcat/Data/Usecase/Workspace/Translations/LocalizationFormatPlaceholder.swift` |
| Plural model (#43) | `LocalizationPluralMessage.swift`, `LocalizationPluralExport.swift`, `LocalizationPluralImport.swift`, `docs/FLUTTER_EXTENSIONS_AND_PLURALS.md` |
| Export | `Replcat/Data/Usecase/Workspace/Translations/ExportAppTranslationsUsecase.swift` |
| Paths | `Replcat/Data/Usecase/Workspace/Translations/AppTranslationPathing.swift` |
| Import | `Replcat/Data/Usecase/Workspace/Translations/ImportAppTranslationsUsecase.swift` |
| Values / overrides | `Replcat/Data/Usecase/Workspace/Translations/TranslationValueUsecase.swift`, `TranslationValueDTO.swift` |
| Override UI | `Replcat/Features/Translations/Key/Detail/EditTranslationsViewModel.swift`, `PerAppOverridesSection.swift` |
| Format picker | `TranslationExportFormat` in `ExportAppTranslationsUsecase.swift` |
| Export preview UI | `Replcat/Features/Workspace/Detail/Apps/Detail/AppExportPreviewSection.swift`, `AppDetailScreen.swift` |
| Platforms | `Replcat/Core/Platforms/SupportedPlatforms.swift` (Android, iOS, React, Flutter) |
| Tests | `ReplcatTests/LocalizationFormatPlaceholderTests.swift`, `ReplcatTests/AppTranslationExportTests.swift`, `ReplcatTests/ImportExportUsecaseTests.swift` |