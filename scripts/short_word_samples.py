"""Generate controlled short-word errors for RepairBenchmark.swift, using bundled data only."""
from pathlib import Path


def main():
    table = Path(__file__).resolve().parents[1] / "Resources" / "fa-context.tsv"
    groups = ["آا", "زضظذ", "صسث", "تط", "حه", "غق"]
    for row in table.read_text(encoding="utf-8").splitlines():
        word, count, *_ = row.split("\t")
        if int(count) < 30 or len(word) not in (4, 5) or not word.isalpha():
            continue
        print("valid", "", word, word, sep="\t")
        for i in range(1, len(word) - 1):
            print("omitted", "", word[:i] + word[i + 1:], word, sep="\t")
        for i, letter in enumerate(word):
            for group in groups:
                if letter in group:
                    substitute = group[(group.index(letter) + 1) % len(group)]
                    print("sound", "", word[:i] + substitute + word[i + 1:], word, sep="\t")


if __name__ == "__main__":
    main()
