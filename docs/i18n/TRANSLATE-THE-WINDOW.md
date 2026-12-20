# Translate the program window

The window of Shramko Goggles Link (every screen, every message) reads its words from one JSON file per language.
You do not need to write code, and you do not need to run the program or any goggles.

1. Copy `gui/ui/i18n/en.json` to `gui/ui/i18n/<code>.json` (`de.json`, `pt-BR.json`, `zh-Hans.json`).
2. Set `"language.name"` to the name of your language in itself ("Deutsch"). It is what the language picker shows.
3. Translate the values only. Never change the keys on the left.
4. Keep every `{placeholder}` exactly as it is (`{name}`, `{url}`, `{error}`): the program fills it in. You may move it.
5. A line you do not translate keeps its key with the English text copied in, as step 1 gave it; never delete a line.
   The test in step 7 then passes, and the window shows English for that line. Do not invent keys.
6. Brand and product names stay: Shramko Goggles Link, DJI Goggles 3, GitHub, DeoVR, YouTube.
7. Check: `python -m pytest tests/test_gui_i18n.py` (it reports a bad file name, a missing `language.name`, an unknown
   key or a lost `{placeholder}`).
8. Open one pull request per language with only your `<code>.json`. No code change is needed: the picker finds the
   file by itself.

With an AI agent: tell it "Translate gui/ui/i18n/en.json into <language> following docs/i18n/TRANSLATE-THE-WINDOW.md,
values only, then run the test in step 7." Without one: any text editor that saves UTF-8 works.

Log lines, report contents, links and command names are not in the file on purpose: they stay English.
