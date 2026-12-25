#!/usr/bin/env python3
"""Fails when words on the screen have uneven capitals.

The rule: text on the screen is one of two things.
  - A label (button, title, heading, tab, chip, menu item, caption): every word
    starts with a capital, except the small words below, which stay lower case
    unless they come first or last. "Free the Rest of Today".
  - A sentence: it ends with a full stop (or … while something is loading).
A question on its own is a label ("What Should I Eat?"). Units after a number
(kg, g) stay as they are. Text that is only spoken by VoiceOver is not checked,
and neither is anything that comes in through \\( ): names he typed stay his.

A line that is not checked says why at its end: `// not a label` (a server answer, a
key), `// spoken` (only read aloud) or `// in a sentence` (a piece of one).
`// labels off: why` and `// labels on` do the same for a stretch of lines.

Names from the server (areas, boards, routines) go through `.titled` in Sources/Design/Titled.swift.

    python3 scripts/label-check.py            check the app
    python3 scripts/label-check.py --test     check this script
"""
import pathlib
import re
import sys

FOLDERS = ["Sources", "Widget", "Share", "Shared"]
SKIP_FILES = ("/Fixture/", "/Previews/")
SMALL_WORDS = set("a an the and or but of to in on at by for from with".split())
UNITS = {"kg", "g", "ml", "lb"}
# Calls whose text nobody sees.
UNSEEN = re.compile(
    r"accessibility(Label|Hint|Value|Identifier|Announcement|AddTraits|InputLabels|Action)|spoken: |debugDescription|announce\(|Announcement"
    r"|fatalError|precondition|assert|[Ll]og(ger)?\.|print\(|NSLog|dateFormat|setLocalizedDateFormat"
    r"|hasPrefix|hasSuffix|addingAttachment"
)
DATE_PATTERN = re.compile(r"[EdMyHhms:/, -]+")
REASON = re.compile(r"// (not a label|spoken|in a sentence)")
VISIBLE_CALL = re.compile(r"(Text|Button|Label|TextField|Section|Toggle|Menu|Picker)\($")


def literals(line):
    """The string literals of one line, nested ones too, as (column, text) with \\( ) shown as \\x00."""
    found = []

    def read(i):
        start, out = i, []
        i += 1
        while i < len(line):
            c = line[i]
            if c == "\\" and line[i + 1 : i + 2] == "(":
                out.append("\x00")
                i, depth = i + 2, 1
                while i < len(line) and depth:
                    if line[i] == '"':
                        i = read(i)
                        continue
                    depth += {"(": 1, ")": -1}.get(line[i], 0)
                    i += 1
                continue
            if c == "\\":
                unicode_escape = re.match(r"\\u\{([0-9A-Fa-f]+)\}", line[i:])
                if unicode_escape:
                    out.append(chr(int(unicode_escape.group(1), 16)))
                    i += unicode_escape.end()
                else:
                    out.append(" " if line[i + 1 : i + 2] == "n" else line[i + 1 : i + 2])
                    i += 2
                continue
            if c == '"':
                found.append((start, "".join(out)))
                return i + 1
            out.append(c)
            i += 1
        return i

    i = 0
    while i < len(line):
        if line.startswith("//", i):
            break
        i = read(i) if line[i] == '"' else i + 1
    return sorted(found)


def is_sentence(text):
    text = text.rstrip(" \u201d'\")")
    if text.endswith((".", "…", "!")) and " " in text.strip():
        return True
    # "What's on your mind? A link works too" is not one question but two sentences.
    return bool(re.search(r"[.?] [A-Z]", text)) and text.endswith((".", "?"))


def as_label(text):
    """The same text with a label's capitals; \\x00 stands for something filled in."""
    if is_sentence(text):
        return text
    words = list(re.finditer(r"\x00|(?<![\w.’'/@])\w[\w’']*", text))
    out = list(text)
    for i, word in enumerate(words):
        said = word.group()
        if not said[0].isalpha() or said in UNITS or text[word.start() - 1 : word.start()] == "\x00":
            continue
        # A colon, a dot or a bracket starts a new label.
        first = i == 0 and not text.startswith(" ") or re.search(r"[:.·(]", text[words[i - 1].end() : word.start()])
        last = i == len(words) - 1 and not text.endswith(" ") or re.match(r"\s*[:.·)]", text[word.end() :])
        joined = "-" in (text[word.start() - 1 : word.start()], text[word.end() : word.end() + 1])  # To-Dos
        small = said.lower() in SMALL_WORDS and not first and not last and not joined
        out[word.start()] = said[0].lower() if small else said[0].upper()
    return "".join(out)


def looks_visible(text, before):
    if DATE_PATTERN.fullmatch(text) or re.search(r"[!=]= $", before):
        return False
    if re.match(r"\s*case \"", before + '"') and ":" not in re.sub(r'"[^"]*"', "", before):
        return False  # the pattern of a case, not what it returns
    plain = text.replace("\x00", "")
    if not re.search(r"[A-Za-z]", plain) or re.search(r"[_{}=<>|\\]|://|\.[a-z]", plain):
        return False
    return bool(re.match(r"\W*[A-Z]", text)) or " " in text or bool(VISIBLE_CALL.search(before))


def check(source):
    off, block = False, False
    for number, line in enumerate(source.split("\n"), 1):
        if "// labels off" in line:
            off = True
        if "// labels on" in line:
            off = False
        if line.lstrip().startswith('"""') or line.rstrip().endswith('"""'):
            block = not block
        if off or block or UNSEEN.search(line) or REASON.search(line):
            continue
        for column, text in literals(line):
            if looks_visible(text, line[:column]) and as_label(text) != text:
                yield number, text.replace("\x00", "…"), as_label(text).replace("\x00", "…")


def self_test():
    good = ["Free the Rest of Today", "What Should I Eat?", "\x00 of \x00", "Nothing moves.", "80 kg", "Opening…",
            "I'm Up Now", "The Day", "\x00 Min · In Stock", "Up at \x00"]
    for text in good:
        assert as_label(text) == text, (text, as_label(text))
    bad = {"Plan tomorrow": "Plan Tomorrow", "Free The Rest Of Today": "Free the Rest of Today", "\x00 left": "\x00 Left",
           "What should I eat?": "What Should I Eat?", "Move to": "Move To", "To-do": "To-Do", "All to-dos here": "All To-Dos Here", "Starts At ": "Starts at ", "1 Of 3": "1 of 3"}
    for text, right in bad.items():
        assert as_label(text) == right, (text, as_label(text))
    assert [t for _, t in literals(r'Text(a ? "One \(b == 1 ? "day" : "x)") left" : "Two")')] == ["One \x00 left", "day", "x)", "Two"]
    assert list(check('Label("25 min", systemImage: "plus")')) and list(check('Label("Not needed", systemImage: "xmark")'))
    assert list(check('Text("done")')) and not list(check('Text("done") // spoken')) and not list(check('case x = "done"'))
    print("label check works")


def main():
    if "--test" in sys.argv:
        return self_test()
    root = pathlib.Path(__file__).resolve().parent.parent
    faults = 0
    for folder in FOLDERS:
        for path in sorted((root / folder).rglob("*.swift")):
            name = str(path.relative_to(root))
            if any(skip in "/" + name for skip in SKIP_FILES):
                continue
            for number, text, right in check(path.read_text()):
                print(f"{name}:{number}: \"{text}\" should be \"{right}\"")
                faults += 1
    if faults:
        print(f"\n{faults} labels with uneven capitals. Use the capitals shown, or end it with a full stop if it is a sentence.")
        sys.exit(1)
    print("labels: capitals are even")


if __name__ == "__main__":
    main()
