"""Build the offline Persian table from a pinned, local PerUDT training file.

python3 scripts/build_fa_context.py /path/to/fa_perdt-ud-train.conllu
The derived table is CC BY-SA 4.0. See Resources/PerDT.txt.
"""
from collections import Counter, defaultdict
from pathlib import Path
import hashlib
import re
import random
import sys
import unicodedata

TRAIN_HASH = "5399c9543e31a9fbe9d994292b7b73b51a6e304e73e308eadc3a5b02c8f29a6d"
ALPHABET = "آابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهیأؤئءۀ"
WORD = re.compile(f"[{ALPHABET}]+(?:‌[{ALPHABET}]+)*")
NORMALIZE = str.maketrans("يىك", "ییک", "ـًٌٍَُِّْٔ")
PUNCT = '.,;:!?،؛؟«»"()…[]–—'


def sequence(text):
    """Emit None between fragments so pairs never cross punctuation."""
    for raw in unicodedata.normalize("NFC", text).translate(NORMALIZE).split():
        word = raw.strip(PUNCT)
        if not word or not WORD.fullmatch(word) or len(word) > 24:
            yield None
            continue
        if raw[0] in PUNCT:
            yield None
        yield word
        if raw[-1] in PUNCT:
            yield None


def build(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != TRAIN_HASH:
        raise ValueError("Expected the pinned PerDT training split. See Resources/PerDT.txt.")
    words = Counter()
    pairs = defaultdict(Counter)
    with path.open(encoding="utf-8") as source:
        for line in source:
            if not line.startswith("# text = "):
                continue
            previous = None
            for word in sequence(line[9:]):
                if word:
                    words[word] += 1
                    if previous:
                        pairs[previous][word] += 1
                previous = word

    output = Path(__file__).resolve().parents[1] / "Resources" / "fa-context.tsv"
    total = 0
    with output.open("w", encoding="utf-8", newline="\n") as table:
        for word, count in words.most_common():
            # Very low-count words block accidental corrections. Single
            # observations are never used as evidence for a word pair.
            row = [word, str(count)]
            for following, n in pairs[word].most_common(128):
                if n < 2:
                    break
                row.extend([following, str(n)])
                total += 1
            table.write("\t".join(row) + "\n")
    base = set((output.parent / "fa.txt").read_text(encoding="utf-8").split())
    print(f"{len(words)} forms, {total} pairs, {len(base.union(words))} distinct forms with Hazm")


def evaluate(path):
    """Emit a fixed sample from the separate test set. Do not mix it into training."""
    expected = "4daf1fbf1bf9e0e36ac15c8ce1fe050740c7dc016cd0fdeb67b785699c1d599d"
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError("Expected the pinned PerDT test split.")
    rng = random.Random(44)
    pairs, valid, typos = [], [], []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("# text = "):
            continue
        earlier, previous = None, None
        for word in sequence(line[9:]):
            if word and len(word) >= 2:
                valid.append(("valid", previous or "", word, word))
                if previous and len(previous) >= 2 and len(previous + word) <= 24:
                    pairs.append(("gap", earlier or "", previous + word, previous + " " + word))
                if len(word) >= 5 and "‌" not in word:
                    i = rng.randrange(1, len(word))
                    if word[i] != word[i - 1]:
                        typo = word[:i - 1] + word[i] + word[i - 1] + word[i + 1:]
                        typos.append(("swap", previous or "", typo, word))
            earlier, previous = previous, word

    for group, n in [(pairs, 1000), (valid, 3000), (typos, 700)]:
        for record in rng.sample(group, n):
            print("\t".join(record))


if __name__ == "__main__":
    if sys.argv[1] == "--evaluate":
        evaluate(Path(sys.argv[2]))
    else:
        build(Path(sys.argv[1]))
