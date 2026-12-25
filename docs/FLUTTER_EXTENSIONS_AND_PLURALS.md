# Flutter ARB, native extensions, and plurals

Design and status for [#43 — Export ARB translations for native extensions and plurals](https://github.com/replcatapp/replcat-mac/issues/43).

**Related:** [EXPORT_FORMATS.md](./EXPORT_FORMATS.md) (current import/export behavior).

---

## Problem

Flutter apps often use **ARB** + `flutter gen-l10n` for in-app UI. **Push notifications**, **home-screen widgets**, and other surfaces still need **Android `res/values`** and **iOS `.strings` / `.stringsdict`**, which do not share ARB’s shape. **Plural** messages differ per platform (CLDR categories, `other` fallback, Android `quantity` vs iOS `NSStringFormat` / `.stringsdict`).

Replcat keeps one **workspace** of keys and values; export must produce valid per-target files without maintaining duplicate translations by hand.

---

## What Replcat does today

| Area | Status |
| ---- | ------ |
| Flutter platform app | `SupportedPlatforms.FLUTTER` |
| Main app strings | **ARB** export/import (`app_<locale>.arb`, flat keys, `@@locale`, plain strings only) |
| Per-app export preview | Copiable keys/values on app detail |
| Android / iOS main app | XML / `.strings` / JSON as before |
| Plural ARB objects, `@metadata` | Import **rejects** non-string ARB values |
| Extension-specific resource paths | **Not automated** — export is one file per Replcat app row |
| `.stringsdict` / `<plurals>` | **Export** from stored plural JSON (iOS `.stringsdict`, Android `<plurals>`, ARB ICU) |

---

## How native extensions consume strings (reference)

Paths vary by project; typical Flutter + native extension layout:

### Android

| Target | Resource file | Notes |
| ------ | ------------- | ----- |
| Main app | `android/app/src/main/res/values/strings.xml` (and `values-<lang>/`) | Often unused when UI is Flutter-only |
| FCM / notification builder | Same module or `android/app/src/main/res/values/strings.xml` | `context.getString(R.string.x)` in Kotlin/Java |
| App widget | `res/values/strings.xml` in app or widget provider module | RemoteViews titles |

Gradle **product flavors** and **manifest merger** can split modules; Replcat does not write into Gradle trees yet — exports are **files you copy** into the right `res/` folder.

### iOS

| Target | Resource | Notes |
| ------ | -------- | ----- |
| Main (Flutter) | Often minimal `Runner/InfoPlist.strings` | UI via ARB |
| Notification Service / Content extension | Extension target’s `*.lproj/Localizable.strings` | Separate target in Xcode |
| Widget extension | Widget target `*.lproj/Localizable.strings` | WidgetKit |

**`.stringsdict`** lives beside `.strings` for plural rules (`Localizable.stringsdict`).

---

## Extension targets without a schema migration (v1 plan)

Until a dedicated `exportTarget` field exists on apps, use **multiple Replcat apps in one workspace**:

1. **Flutter** — platform Flutter → ARB only.
2. **Android (notifications)** — platform Android → `strings.xml`; **exclude** keys not needed in notifications via per-key app inclusion.
3. **iOS (widget)** — platform iOS → `.strings`; same inclusion rules.

Traceability:

- Shared wording: one key, default value (`appId == nil`), included in all relevant apps.
- Extension-only copy: same key with **per-app override** or key only included in that app (others in `excludedApps`).
- Group naming convention (recommended): `extensions › notifications › title` so export preview shows full paths.

**Future (v2):** optional `AppExportProfile` on `WSAppDTO` (e.g. `main`, `androidExtension`, `iosExtension`) to suggest default filenames and path hints in the export UI — not required for the model above.

---

## Canonical plural message model (task 2)

Implementation: `LocalizationPluralMessage.swift`.

### Storage in workspace

Plural messages are stored in the **same** `TranslationValueEntity.value` string field using a JSON envelope (ordinary keys remain plain text):

```json
{
  "plural": {
    "argument": "count",
    "kind": "cardinal",
    "forms": {
      "one": "%1$d item",
      "other": "%1$d items"
    }
  }
}
```

| Field | Rule |
| ----- | ---- |
| `argument` | ICU placeholder name (`count`, `n`, …) used at export time |
| `kind` | `cardinal` (default) or `ordinal` |
| `forms` | Map of **CLDR category** → format string |
| Form strings | Canonical **printf** in workspace (`%1$d`, `%1$s`, `%%`) per [#42](./EXPORT_FORMATS.md) |

### Supported categories

`zero`, `one`, `two`, `few`, `many`, `other`.

- **`other` is required** for every plural message (ICU + platform fallback).
- Unsupported categories for a locale at export time → reported error, not silent drop.
- **Exact-number** selectors (`=0`, `=1` in ARB) → future mapping layer; canonical storage may add `"exact": {"0": "no items"}` in a later revision.

### Detection

`LocalizationPluralMessage.parseStoredValue(_:)`:

- Plain text → `.plain`
- Valid `{"plural":…}` → `.plural`
- Invalid JSON / invalid shape → error with reason (for export/import UI)

### Export mapping (task 4)

| Platform | Output |
| -------- | ------ |
| Flutter ARB | ICU `{count, plural, …}` + `@key` `placeholders` metadata |
| Android XML | `<plurals>` with `quantity` per stored category |
| iOS | **`.stringsdict`** export (plural keys only); plain keys stay in `.strings` |
| JSON / `.strings` | Error — use nested JSON only for plain strings; plurals need formats above |

Plural rules follow **platform locale data**, not 1:1 category names across Android and iOS.

---

## Limitations (current release)

- No automatic copy into Xcode / Gradle project paths.
- ARB **ICU plural strings** and Android **`<plurals>`** import to canonical JSON; **`.stringsdict`** import supported.
- ARB object-shaped plural entries (non-string values) are still rejected.
- **Edit key → “Plural message”** toggles structured forms (argument, one/other, optional categories) per language.

---

## Issue #43 checklist

- [x] Document current ARB support and native extension packaging (this file)
- [x] Decide extension association (multiple Replcat apps + inclusion/overrides)
- [x] Define canonical plural model (`LocalizationPluralMessage`)
- [x] Map plurals to Android / iOS / ARB export
- [x] Exporter tests for plurals and extension-targeted strings
- [x] User-facing setup guide in app UI (`AppExportGuidanceView` on app detail)