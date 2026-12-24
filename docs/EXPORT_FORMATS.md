# App translation export formats

Reference for how Replcat turns workspace keys into per-app, per-language files. Traced for [#42 — normalize format placeholders during localization export](https://github.com/replcatapp/replcat-mac/issues/42) (task 1: current behavior).

**Workspace backup** (`.replcat.json` from Settings) is a separate path: `ExportWorkspaceUsecase` → `WorkspaceSnapshotCodec`. It serializes Core Data as JSON and does not run platform string rendering. This document covers **app translation export** only.

---

## Entry points and call chain

| Step | Location | What happens |
| ---- | -------- | -------------- |
| UI | `AppDetailScreen.exportTranslations()` | User picks language + format (Android: XML/JSON; iOS: `.strings`/JSON; React: JSON). Calls use case, then `NSSavePanel` write. |
| DI | `TranslationContainerDI.exportAppTranslationsUsecase` | `ExportAppTranslationsUsecase(repo: trslnRepo)` |
| Use case | `ExportAppTranslationsUsecase.export(workspaceId:appId:lang:format:)` | Loads keys/groups/values, builds entries, validates paths, renders file text. |
| Import (inverse) | `AppTranslationImportSection` → `ImportAppTranslationsUsecase` | Parse file → review UI → `apply` writes values via `TranslationValueUsecase`. |

### `ExportAppTranslationsUsecase.export` pipeline

1. **Load** all translation keys and groups for the workspace.
2. **Filter keys** to those not in the key’s `excludedApps` list for the target `appId`.
3. **Load values** for those keys where `lang` matches the export language.
4. **Resolve effective string per key** (per-app override rules — see below).
5. **Drop** keys with no value or an empty string for that language.
6. **Path** each key: `AppTranslationPathing.fullPath` = ancestor group keys + key name (root’s default group is omitted from the path).
7. **Validate** uniqueness / JSON nesting rules (`validate(entries:format:)`).
8. **Render** by format:
   - `renderXML` → `escapeAndroidXML` on each value
   - `renderAppleStrings` → `escapeAppleStrings` on keys and values
   - `renderJSON` → nested objects; optional `""` leaf when a string and child keys share a path

There is **no** step today that interprets or rewrites `printf`-style format placeholders (`%1$s`, `%@`, etc.). Stored text is emitted after markup escaping only.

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

Import does **not** normalize placeholders when saving; parsed value strings are stored as read from the file (after format-specific unescape).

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

### JSON

- **Shape:** nested objects matching group hierarchy; React apps use filenames like `en.json` (`TranslationExportFormat.suggestedFileName`).
- **Collisions:** if a leaf string and nested keys share a path, the parent string is stored under `""` inside the object (`AppTranslationPathing.jsonNodeValueKey`); import flattens `""` back to the parent path.
- **Escaping:** `JSONSerialization` on UTF-8 strings (standard JSON string escaping only).
- **Placeholders:** passed through unchanged (often `{{var}}` on web, or printf if authors use it).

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
| **Migration** | No Core Data rewrite: call `canonicalize` when importing or before save/export (tasks 3+). `LocalizationFormatPlaceholderSourceHint` reserved for stricter Apple/Android import paths. |

Export still emits stored text unchanged until task 3 wires `canonicalize` / `render` into `ExportAppTranslationsUsecase`.

---

## Placeholder and format-string behavior (current export)

Until export normalization lands, whatever is stored in Core Data is what export writes (after markup escape), even if it is not canonical.

| Concern | Current behavior |
| ------- | ------------------ |
| Android `String.format` / `getString` | Expects e.g. `%1$s`, `%2$d`. Export emits stored text as-is. |
| Apple `String(format:)`, `NSString` | Object arguments expect `%@` / `%n$@`; `%s` is C-string style and is **not** converted today. |
| Positional order | Preserved literally; no reordering. |
| Literal percent | `%%` preserved if present in storage. |
| Non-printf templates (`{name}`, `{{x}}`) | Preserved; no special handling. |
| Per-app override | Full string replacement; same passthrough + escape as default. |
| AI translate | `TranslationAIPromptBuilder` instructs the model to preserve placeholders exactly (`%@`, `%d`, `{name}`, etc.). |

**Gap (issue #42):** sharing one logical string across Android and iOS requires either manually maintaining different specifiers (`%1$s` vs `%1$@`) or using per-app overrides. Export does not map between platform specifier conventions.

---

## Validation errors (export)

Before rendering, `validate` may throw `AppTranslationExportError`:

- **Duplicate output identity** for the same format (path collision after flattening / dot paths / JSON segment join).
- **`invalidJSON`** only if `JSONSerialization` fails after tree build (not placeholder-related).

Malformed or unsupported placeholders do **not** currently fail export.

---

## Suggested hook for future work (#42)

Normalize or render placeholders in one place **after** resolving the effective value and **before** format-specific escaping:

```text
effectiveValue → [future: LocalizationFormatPlaceholder.render(..., format)] → escape* → file
```

Symmetric **import** hook (optional): canonicalize after `unescape*` and before `TranslationValueUsecase.save`.

---

## Related files

| Area | File |
| ---- | ---- |
| Canonical placeholders | `Replcat/Data/Usecase/Workspace/Translations/LocalizationFormatPlaceholder.swift` |
| Export | `Replcat/Data/Usecase/Workspace/Translations/ExportAppTranslationsUsecase.swift` |
| Paths | `Replcat/Data/Usecase/Workspace/Translations/AppTranslationPathing.swift` |
| Import | `Replcat/Data/Usecase/Workspace/Translations/ImportAppTranslationsUsecase.swift` |
| Values / overrides | `Replcat/Data/Usecase/Workspace/Translations/TranslationValueUsecase.swift`, `TranslationValueDTO.swift` |
| Override UI | `Replcat/Features/Translations/Key/Detail/EditTranslationsViewModel.swift`, `PerAppOverridesSection.swift` |
| Format picker | `TranslationExportFormat` in `ExportAppTranslationsUsecase.swift` |
| Tests | `ReplcatTests/LocalizationFormatPlaceholderTests.swift`, `ReplcatTests/AppTranslationExportTests.swift`, `ReplcatTests/ImportExportUsecaseTests.swift` |