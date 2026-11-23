#!/bin/sh
# Measures launch, typing, search, memory and idle CPU against a generated vault.
#   scripts/bench.sh          # 10,000 notes plus a 5 MB note
#   scripts/bench.sh 300      # a smaller vault
# The window sits behind every other app; nothing in your own vault or settings is touched.
set -e
cd "$(dirname "$0")/.."
NOTES=${1:-10000}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"; defaults delete writer-bench >/dev/null 2>&1 || true' EXIT
python3 - "$WORK/Vault" "$NOTES" <<'PY'
import os, random, sys
root, count = sys.argv[1], int(sys.argv[2])
random.seed(7)
words = ("the of and to in a is that for it as was with be by on not this are or from at which but have an they you "
         "were her there would their we been has when who will more no if out so what up about into than them can only "
         "other new some could time these two may then first any now such like over even most made after also many "
         "before must through back years where much way well down should because each just people how little state "
         "good very make world still own see work long get here between both life being under never day same another").split()
dirs = ["Writing", "Reading", "Projects", "Learning", "Life", "Work", "Journal", "Archive"]
for d in dirs: os.makedirs(f"{root}/{d}", exist_ok=True)
names = [f"Note {i:05d}" for i in range(count)]
for i, n in enumerate(names):
    body = [f"# {n}\n"]
    for _ in range(6):
        s = " ".join(random.choice(words) for _ in range(50))
        if random.random() < 0.5: s += f" See [[{random.choice(names)}]]."
        if random.random() < 0.2: s += " **bold** and `code` and ==mark==."
        body.append(s + "\n\n")
    body.append("- [ ] a task\n- [x] done\n")
    open(f"{root}/{dirs[i % 8]}/{n}.md", "w").write("".join(body))
para = " ".join(random.choice(words) for _ in range(120))
with open(f"{root}/Big.md", "w") as f:
    f.write("# Big\n\n"); k = 0
    while f.tell() < 5_000_000:
        k += 1; f.write(f"## Section {k}\n\n{para} **bold** *it* [[Note 00001]]\n\n- item\n- [ ] task\n\n")
open(f"{root}/Math.md", "w").write("# Math\n\n$$\\int_0^1 x^2\\,dx = \\frac13$$\n\nInline $e^{i\\pi}+1=0$.\n\n```mermaid\ngraph LR\nA-->B-->C\n```\n")
open(f"{root}/Hello.md", "w").write("# Hello\n\nA small note with [[Note 00001]].\n")
PY
SRCS=$(ls Sources/Writer/*.swift | grep -v '/App.swift$')
swiftc -O -module-name WriterBench -framework WebKit $SRCS scripts/bench/main.swift -o "$WORK/writer-bench"
"$WORK/writer-bench" "$WORK/Vault" warm >/dev/null 2>&1   # first launch after a build is cold
"$WORK/writer-bench" "$WORK/Vault" 2>/dev/null
