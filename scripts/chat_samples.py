"""Generate edits for a held-out conversational sample, without using it for training."""
from hashlib import sha256
from pathlib import Path
from random import Random
import sys
from build_fa_context import sequence


def samples(path):
    raw = path.read_bytes()
    if sha256(raw).hexdigest() != "9ec355b8ef0188a4c877b312d2ef5047ae82c6a72786c444e507c0b61f162d06":
        raise ValueError("Expected the pinned iPerUDT test file")
    rng = Random(87)
    groups = {"joiner": [], "swap": [], "valid": []}
    for line in raw.decode().splitlines():
        if not line.startswith("# text = "):
            continue
        previous = None
        for word in sequence(line[9:]):
            if word and len(word) >= 3:
                item = (previous or "", word, word)
                groups["valid"].append(item)
                if "‌" in word:
                    groups["joiner"].append((previous or "", word.replace("‌", ""), word))
                elif len(word) >= 5:
                    i = rng.randrange(1, len(word))
                    if word[i] != word[i - 1]:
                        typo = word[:i-1] + word[i] + word[i-1] + word[i+1:]
                        groups["swap"].append((previous or "", typo, word))
            previous = word
    for group, rows in groups.items():
        for record in rng.sample(rows, min(len(rows), 1500 if group == "valid" else 600)):
            print(group, *record, sep="\t")


if __name__ == "__main__":
    samples(Path(sys.argv[1]))
