#!/bin/bash
# Checks that the German translation matches the English source strings of the app.
#
#   scripts/check_localization.sh
#
# English is the literal in the Swift code; German lives in app/Resources/de.lproj/Localizable.strings.
# Every user-visible string must have a German entry, and every German entry must still be used.
#
# The keys come from the Swift compiler itself (-emit-localized-strings, the extractor Xcode uses for
# string catalogs). genstrings was tried first and is not good enough here: even with -SwiftUI it misses
# String(localized:), Link, Label and accessibility labels, and it writes %@ for integer interpolations,
# while SwiftUI and String(localized:) look the text up with %lld.
#
# Needs: swift, python3, plutil (all there with Xcode or the Command Line Tools on a Mac).
#
# Part of Goggles Link for Mac (AGPL-3.0-or-later).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RESOURCES="$ROOT/app/Resources"
GERMAN="$RESOURCES/de.lproj/Localizable.strings"
ENGLISH="$RESOURCES/en.lproj/Localizable.strings"

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/strings"

for file in "$GERMAN" "$ENGLISH"; do
  [ -f "$file" ] || die "missing $file"
  plutil -lint "$file" >/dev/null || die "$file is not a valid .strings file"
done

# A separate scratch path makes the compiler visit every source file, so no key is skipped
# because an earlier build was still up to date.
# -emit-localized-strings is an Apple Xcode compiler flag not present in open-source Swift.org
# toolchains (such as those managed by swiftly); prefer Apple's /usr/bin/swift shim.
SWIFT_BIN="swift"
if [ -x /usr/bin/swift ]; then
  SWIFT_BIN="/usr/bin/swift"
fi
env -u TOOLCHAINS "$SWIFT_BIN" build --package-path "$ROOT/app" --scratch-path "$WORK/build" \
  -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$WORK/strings" \
  >"$WORK/build.log" 2>&1 || { cat "$WORK/build.log" >&2; die "the Swift build for the string extraction failed"; }

plutil -convert json -o "$WORK/german.json" "$GERMAN"

python3 -I - "$WORK/strings" "$WORK/german.json" <<'PY'
import json
import pathlib
import sys

strings_dir, german_path = sys.argv[1:3]

source = set()
for data_file in sorted(pathlib.Path(strings_dir).glob("*.stringsdata")):
    tables = json.loads(data_file.read_text(encoding="utf-8")).get("tables", {})
    for table, entries in tables.items():
        if table != "Localizable":
            sys.exit(f"ERROR: {data_file.name} uses the string table '{table}'; only Localizable is shipped")
        source.update(entry["key"] for entry in entries)

german = set(json.loads(pathlib.Path(german_path).read_text(encoding="utf-8")))

untranslated = sorted(source - german)
unused = sorted(german - source)

def show(title, keys):
    print(f"{title} ({len(keys)}):", file=sys.stderr)
    for key in keys:
        print(f"  {key!r}", file=sys.stderr)

if untranslated:
    show("In the source, but not in de.lproj/Localizable.strings", untranslated)
if unused:
    show("In de.lproj/Localizable.strings, but not used in the source", unused)
if untranslated or unused:
    sys.exit(1)
print(f"Localization ok: {len(source)} strings, all translated to German, none unused.")
PY
