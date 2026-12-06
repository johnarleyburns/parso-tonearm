#!/bin/bash
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

# Keep the catalog contract executable. Xcode will happily compile a catalog
# with one missing locale and silently fall back to English, which is exactly
# the kind of release-only gap this project is trying to eliminate.
python3 - <<'PY'
import json
import pathlib
import re
import sys

locales = {"en", "zh-Hans", "es", "fr", "de", "ja", "pt-BR"}
catalogs = [
    pathlib.Path("Resources/Localizable.xcstrings"),
    pathlib.Path("Resources/AppShortcuts.xcstrings"),
    pathlib.Path("Resources/InfoPlist.xcstrings"),
    pathlib.Path("Sources/Discovery/Localization/Localizable.xcstrings"),
    pathlib.Path("WatchApp/AppShortcuts.xcstrings"),
    pathlib.Path("ShareExtension/Localizable.xcstrings"),
    pathlib.Path("WatchApp/Localizable.xcstrings"),
    pathlib.Path("SiriIntentsExtension/Localizable.xcstrings"),
    pathlib.Path("WidgetsExtension/Localizable.xcstrings"),
    pathlib.Path("WatchWidgets/Localizable.xcstrings"),
]
errors = []

def values_for(localization):
    unit = localization.get("stringUnit")
    if unit:
        return [unit.get("value", "")]
    string_set = localization.get("stringSet")
    if string_set:
        return list(string_set.get("values", []))
    variations = localization.get("variations", {})
    values = []
    for category in variations.values():
        for variant in category.values():
            values.extend(values_for(variant))
    return values

for path in catalogs:
    if not path.is_file():
        errors.append(f"missing catalog: {path}")
        continue
    try:
        data = json.loads(path.read_text())
    except Exception as exc:
        errors.append(f"invalid JSON in {path}: {exc}")
        continue
    for key, entry in data.get("strings", {}).items():
        if entry.get("shouldTranslate") is False:
            continue
        if entry.get("extractionState") == "stale":
            errors.append(f"{path}: {key!r} is stale; run scripts/sync-localization-catalogs.sh and remove it")
            continue
        actual = set(entry.get("localizations", {}))
        missing = locales - actual
        if missing:
            errors.append(f"{path}: {key!r} missing {', '.join(sorted(missing))}")
        for locale, localization in entry.get("localizations", {}).items():
                if not any(str(value).strip() for value in values_for(localization)):
                    errors.append(f"{path}: {key!r} has an empty {locale} value")

# SwiftUI literals are extractable at build time, but a manually maintained
# catalog can otherwise pass while silently omitting newly added interface
# copy. Keep the app catalog at least as complete as the source literals.
call_pattern = re.compile(r'(?:Text|Button|Section|Label|Toggle|Picker|NavigationLink|LabeledContent)\s*\(\s*"((?:\\.|[^"\\])*)"')
source_literals = set()
for root in (pathlib.Path("Sources/Features/Mix"),):
    for path in root.rglob("*.swift"):
        if path.name == "LocalizedCopy.swift":
            continue
        for match in call_pattern.finditer(path.read_text(errors="ignore")):
            key = match.group(1)
            # Interpolated SwiftUI strings are format keys and are extracted
            # separately by Xcode; this guard only checks literal copy that
            # can be represented by a catalog key.
            if key and "\\(" not in key:
                source_literals.add(key)
catalog_keys = set(json.loads(pathlib.Path("Resources/Localizable.xcstrings").read_text()).get("strings", {}))
for key in sorted(source_literals - catalog_keys):
    errors.append(f"Resources/Localizable.xcstrings: extracted interface string missing {key!r}")

info = pathlib.Path("Resources/InfoPlist.xcstrings")
if info.is_file():
    display = json.loads(info.read_text()).get("strings", {}).get("CFBundleDisplayName", {})
    for locale, localization in display.get("localizations", {}).items():
        if "Platterhead" not in " ".join(values_for(localization)):
            errors.append(f"{info}: CFBundleDisplayName must remain Platterhead in {locale}")

# A ratchet catches newly introduced hand-written plural branches while the
# existing strings are migrated incrementally into catalog entries. Keep this
# baseline in the guard, rather than allowing the count to grow silently.
plural_pattern = re.compile(r"==\s*1\s*\?")
plural_hits = []
for root in (pathlib.Path("Sources"), pathlib.Path("WatchApp"), pathlib.Path("WidgetsExtension"), pathlib.Path("ShareExtension")):
    for path in root.rglob("*.swift"):
        if path.name == "LocalizedCopy.swift":
            continue
        for line_number, line in enumerate(path.read_text(errors="ignore").splitlines(), 1):
            if plural_pattern.search(line):
                plural_hits.append((path, line_number))
if len(plural_hits) > 1:
    errors.append(f"hand-written plural branches grew from the current baseline of 1 to {len(plural_hits)}")


# Target-aware source coverage. The app, Watch app, widgets and extensions use
# separate catalogs; comparing every target to the app catalog produced false
# positives in earlier audits. This check mirrors the literal call shapes the
# app actually uses and requires every extracted literal to exist in the
# catalog the target compiles.
coverage = [
    (["Sources/Features", "Sources/App", "Sources/DesignSystem", "Sources/Domain",
      "Sources/Support", "Sources/Remote", "Sources/Audio", "Sources/Data",
      "Sources/Intents", "Sources/Media", "Sources/Share", "Sources/Art",
      "Sources/IA", "Sources/WatchProtocol", "Sources/WatchCore", "Sources/WatchSync",
      "Sources/StarterGeneratorSupport"],
     "Resources/Localizable.xcstrings"),
    (["WatchApp", "Sources/WatchProtocol", "Sources/WatchCore", "Sources/WatchSync"],
     "WatchApp/Localizable.xcstrings"),
    (["WidgetsExtension"], "WidgetsExtension/Localizable.xcstrings"),
    (["WatchWidgets"], "WatchWidgets/Localizable.xcstrings"),
    (["ShareExtension"], "ShareExtension/Localizable.xcstrings"),
    (["SiriIntentsExtension"], "SiriIntentsExtension/Localizable.xcstrings"),
    (["Sources/Discovery"], "Sources/Discovery/Localization/Localizable.xcstrings"),
]
ui_calls = re.compile(
    r'\b(?:Text|Button|Label|Section|Toggle|Picker|NavigationLink|confirmationDialog|alert|'
    r'navigationTitle|SettingsRow|settingToggle|aboutRow|privacyPoint|EmptyStateView)\s*\(\s*"((?:\\.|[^"\\])*)"')
ui_labels = re.compile(
    r'\b(?:title|detail|message|placeholder|prompt|accessibilityLabel|accessibilityHint|'
    r'accessibilityValue|navigationTitle)\s*:\s*(?:Text\()?"((?:\\.|[^"\\])*)"')
accessibility_calls = re.compile(
    r'\.\s*(?:accessibilityLabel|accessibilityHint|accessibilityValue)\s*\(\s*"((?:\\.|[^"\\])*)"')
privacy_bodies = re.compile(
    r'\bprivacyPoint\s*\(\s*"(?:\\.|[^"\\])*"\s*,\s*"((?:\\.|[^"\\])*)"')
management_values = re.compile(
    r'\bmanagementRow\s*\(\s*label:\s*"(?:\\.|[^"\\])*"\s*,\s*value:\s*"((?:\\.|[^"\\])*)"')
setting_subs = re.compile(
    r'\bsettingToggle\s*\(\s*"(?:\\.|[^"\\])*"\s*,\s*"((?:\\.|[^"\\])*)"')
localized_init = re.compile(r'String\(\s*localized:\s*"((?:\\.|[^"\\])*)"')
def unescape(value):
    return value.replace(r'\n', '\n').replace(r'\"', '"').replace(r'\\', '\\')
for roots, catalog_path in coverage:
    catalog = json.loads(pathlib.Path(catalog_path).read_text()).get("strings", {})
    for root in roots:
        for path in pathlib.Path(root).rglob("*.swift"):
            text = path.read_text(errors="ignore")
            for pattern in (ui_calls, ui_labels, accessibility_calls, privacy_bodies,
                            management_values, setting_subs, localized_init):
                for match in pattern.finditer(text):
                    raw = match.group(1)
                    if "\\(" in raw or not raw.strip() or raw.startswith("http"):
                        continue
                    key = unescape(raw)
                    if key not in catalog:
                        errors.append(f"{catalog_path}: {path} literal missing {key!r}")

# Every key must carry a value for every supported app language. Genres and
# brand names legitimately keep their English spelling, but a missing unit is
# always a localization gap. Recognize all three xcstrings value shapes:
# stringUnit, stringSet (App Shortcuts) and plural variations.
SUPPORTED_LOCALES = ("en", "de", "es", "fr", "ja", "pt-BR", "zh-Hans")

def has_localized_value(entry):
    if not isinstance(entry, dict):
        return False
    unit = entry.get("stringUnit")
    if isinstance(unit, dict) and unit.get("value"):
        return True
    string_set = entry.get("stringSet")
    if isinstance(string_set, dict) and any(v for v in string_set.get("values", []) if v):
        return True
    variations = entry.get("variations")
    if isinstance(variations, dict):
        for plural in variations.get("plural", {}).values():
            unit = plural.get("stringUnit") if isinstance(plural, dict) else None
            if isinstance(unit, dict) and unit.get("value"):
                return True
    return False

for catalog_path in catalogs:
    catalog = json.loads(pathlib.Path(catalog_path).read_text()).get("strings", {})
    for key, entry in catalog.items():
        if key == "":
            continue
        localizations = entry.get("localizations", {})
        for locale in SUPPORTED_LOCALES:
            if not has_localized_value(localizations.get(locale, {})):
                errors.append(f"{catalog_path}: missing {locale} translation for {key!r}")

if errors:
    print("localization catalog guard failed:")
    print("\n".join(f"  - {error}" for error in errors))
    sys.exit(1)
print(f"localization catalog guard: {len(catalogs)} catalogs, all seven locales present")
PY
