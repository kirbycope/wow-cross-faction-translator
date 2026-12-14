"""Builds Cross-Faction Translator's data files from their sources.

    python3 tools/build_data.py [--build 1.60.1.71346]

Writes, into CrossFactionTranslator/:
  Languages.lua  Orcish (1) and Common (7) from the client's LanguageWords table, read from
                 wago.tools for the given build, grouped by word length in record order.
  Words.lua      The 8,000 most frequent English words in Tatoeba's sentences, with counts.
  Pairs.lua      How often each word follows another in the same sentences.
and tests/fixtures/heldout.txt, short sentences kept out of the counts, for the accuracy test.

Downloads are cached in tools/.cache/ (git-ignored). Delete it to fetch fresh copies.
"""

import argparse
import bz2
import collections
import csv
import io
import os
import re
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, "tools", ".cache")
ADDON = os.path.join(ROOT, "CrossFactionTranslator")

LANGUAGES = {1: "Orcish", 7: "Common"}
VOCAB = 8000          # words kept
PAIR_MIN = 40         # a pair must be seen this often to be kept
HELDOUT_EVERY = 50    # every 50th sentence is kept out of the counts
HELDOUT_KEEP = 300    # how many of those go into the test fixture
PROPER_RATIO = 0.5    # dropped when capitalised this often away from the start of a sentence

TATOEBA = "https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2"
WAGO = "https://wago.tools/db2/LanguageWords/csv?build={build}"

# Blizzard's Storm SStrHash, as the server uses it to pick a language word (TrinityCore's
# LanguageMgr.cpp). Kept here so the Python tests can check the Lua copy against it.
HASH_TABLE = (
    0x486E26EE, 0xDCAA16B3, 0xE1918EEF, 0x202DAFDB,
    0x341C7DC7, 0x1C365303, 0x40EF2D37, 0x65FD5E49,
    0xD6057177, 0x904ECE93, 0x1C38024F, 0x98FD323B,
    0xE3061AE7, 0xA39B0FA1, 0x9797F25F, 0xE4444563,
)
MASK = 0xFFFFFFFF


def sstr_hash(word):
    seed, shift = 0x7FED7FED, 0xEEEEEEEE
    for c in word.encode("latin-1"):
        if c == 0x2F:
            c = 0x5C
        elif 0x61 <= c <= 0x7A:
            c -= 0x20
        seed = ((HASH_TABLE[c >> 4] - HASH_TABLE[c & 0xF]) & MASK) ^ ((shift + seed) & MASK)
        shift = (c + seed + 33 * shift + 3) & MASK
    return seed or 1


def tokenize(sentence):
    """Words as the server sees them: punctuation becomes a space, apostrophes stay."""
    s = sentence.replace("’", "'")
    out = []
    for raw in re.sub(r"[^A-Za-z0-9']", " ", s).split():
        if raw.strip("'") and len(raw) <= 18:
            out.append(raw)
    return out


def split_sentences(line):
    """A line can hold several sentences and quoted speech, each starting with a capital."""
    return [s for s in re.split(r"[.!?;:\"\u201c\u201d\u2026]+|\s[-\u2013\u2014]+\s", line) if s.strip()]


def fetch(url, name):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        print("downloading", url)
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req) as r, open(path + ".part", "wb") as f:
            f.write(r.read())
        os.replace(path + ".part", path)
    return path


def group_language_words(rows):
    """{language: {length: [word, ...]}} in record (ID) order, lengths capped at 18 like the server."""
    groups = {lang: collections.defaultdict(list) for lang in LANGUAGES}
    for row in sorted(rows, key=lambda r: int(r["ID"])):
        lang = int(row["LanguageID"])
        if lang in groups:
            groups[lang][min(18, len(row["Word"]))].append(row["Word"])
    return groups


def count_corpus(lines):
    """Unigram and pair counts over lower-cased words, with likely proper nouns removed."""
    uni = collections.Counter()
    caps = collections.Counter()
    mid = collections.Counter()
    pairs = collections.Counter()
    starts = collections.Counter()
    heldout = []
    for i, line in enumerate(lines):
        if i % HELDOUT_EVERY == 0:
            words = tokenize(line)
            if 2 <= len(words) <= 10 and len(heldout) < HELDOUT_KEEP * 4:
                heldout.append([w.lower() for w in words])
            continue
        for sentence in split_sentences(line):
            words = tokenize(sentence)
            if not words:
                continue
            for j, w in enumerate(words):
                if j > 0 and w.lower() != "i" and not w.lower().startswith("i'"):
                    mid[w.lower()] += 1
                    if w[0].isupper():
                        caps[w.lower()] += 1
            low = [w.lower() for w in words]
            uni.update(low)
            starts[low[0]] += 1
            pairs.update(zip(low, low[1:]))
    proper = {w for w, n in mid.items() if n >= 5 and caps[w] / n >= PROPER_RATIO}
    return uni, pairs, starts, proper, heldout


def lua_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_languages(groups, build):
    lines = [
        "-- Generated by tools/build_data.py from the client's LanguageWords table",
        f"-- (wago.tools, build {build}). Do not edit by hand.",
        "-- Each language's words grouped by length, in record order: the server picks from these.",
        "local _, ns = ...",
        "ns.LanguageWords = {",
    ]
    for lang, name in LANGUAGES.items():
        lines.append(f"\t[{lang}] = {{ -- {name}")
        for length in sorted(groups[lang]):
            words = ", ".join(lua_string(w) for w in groups[lang][length])
            lines.append(f"\t\t[{length}] = {{ {words} }},")
        lines.append("\t},")
    lines.append("}")
    with open(os.path.join(ADDON, "Languages.lua"), "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def build_vocab(uni, proper):
    return [w for w, _ in uni.most_common() if w not in proper and re.fullmatch(r"[a-z0-9']+", w)][:VOCAB]


def write_words(vocab, uni):
    total = sum(uni[w] for w in vocab)
    lines = [
        "-- Generated by tools/build_data.py from Tatoeba's English sentences",
        "-- (https://tatoeba.org, CC BY 2.0 FR). Do not edit by hand.",
        "-- The most frequent words, most frequent first, and how often each was seen.",
        "local _, ns = ...",
        f"ns.WordTotal = {total}",
        "ns.Words = {",
    ]
    for i in range(0, len(vocab), 12):
        lines.append("\t" + ", ".join(lua_string(w) for w in vocab[i:i + 12]) + ",")
    lines.append("}")
    lines.append("ns.WordCounts = {")
    for i in range(0, len(vocab), 16):
        lines.append("\t" + ", ".join(str(uni[w]) for w in vocab[i:i + 16]) + ",")
    lines.append("}")
    with open(os.path.join(ADDON, "Words.lua"), "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


def write_pairs(vocab, pairs, starts, uni):
    index = {w: i + 1 for i, w in enumerate(vocab)}
    follows = collections.defaultdict(list)
    context = collections.Counter()
    for (a, b), n in pairs.items():
        context[a] += n
        if n >= PAIR_MIN and a in index and b in index:
            follows[index[a]].append((index[b], n))
    kept = 0
    lines = [
        "-- Generated by tools/build_data.py from Tatoeba's English sentences",
        "-- (https://tatoeba.org, CC BY 2.0 FR). Do not edit by hand.",
        "-- Pairs[a] is \"total b n b n ...\": how often word a was followed by anything, then each",
        "-- word index b that followed it at least " + str(PAIR_MIN) + " times and how often.",
        "-- Pairs[0] is the same for the start of a sentence.",
        "local _, ns = ...",
        "ns.Pairs = {",
    ]
    start_items = sorted(((index[w], n) for w, n in starts.items() if n >= PAIR_MIN and w in index))
    lines.append("\t[0] = " + lua_string(" ".join([str(sum(starts.values()))] + [f"{b} {n}" for b, n in start_items])) + ",")
    kept += len(start_items)
    for a in sorted(follows):
        items = sorted(follows[a])
        kept += len(items)
        body = " ".join([str(context[vocab[a - 1]])] + [f"{b} {n}" for b, n in items])
        lines.append(f"\t[{a}] = {lua_string(body)},")
    lines.append("}")
    with open(os.path.join(ADDON, "Pairs.lua"), "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return kept


def write_heldout(heldout, vocab):
    known = set(vocab)
    keep = [s for s in heldout if all(w in known for w in s)][:HELDOUT_KEEP]
    path = os.path.join(ROOT, "tests", "fixtures", "heldout.txt")
    with open(path, "w", newline="\n") as f:
        f.write("# Tatoeba sentences (https://tatoeba.org, CC BY 2.0 FR) kept out of the counts, for the\n")
        f.write("# decoder accuracy test. Generated by tools/build_data.py.\n")
        for s in keep:
            f.write(" ".join(s) + "\n")
    return len(keep)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--build", default="1.60.1.71346", help="client build to read LanguageWords from")
    args = ap.parse_args()

    csv_path = fetch(WAGO.format(build=args.build), f"LanguageWords-{args.build}.csv")
    with open(csv_path, encoding="utf-8") as f:
        groups = group_language_words(list(csv.DictReader(f)))
    write_languages(groups, args.build)

    tsv = fetch(TATOEBA, "eng_sentences.tsv.bz2")
    with bz2.open(tsv, "rt", encoding="utf-8") as f:
        lines = (row.split("\t", 2)[2] for row in f if row.count("\t") >= 2)
        uni, pairs, starts, proper, heldout = count_corpus(lines)
    vocab = build_vocab(uni, proper)
    write_words(vocab, uni)
    kept = write_pairs(vocab, pairs, starts, uni)
    n = write_heldout(heldout, vocab)
    print(f"{len(vocab)} words, {kept} pairs, {n} held-out sentences, {len(proper)} proper nouns dropped")


if __name__ == "__main__":
    main()
