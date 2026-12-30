"""Rebuild VazheKey's compact offline spelling index. See docs/persian.fa.md."""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path
import struct
import math
from build_fa_context import WORD, NORMALIZE, sequence

ROOT = Path(__file__).resolve().parents[1]
JOIN = "\u200c"
HASHES = {
    "words.dat": "e9e212a774beb05c1bfe2fe7646d068e11e093f78696fc23fbbc2baa2b795fe1",
    "lexicon": "4eeb621442cf38d6d9aac2923daced2b8ae17c770773a7260a02f3c3957daff6",
    "dic_users": "c15bb74d22e3dc5ad056b1bbaf26f2f8f8ff408e1578d2f96903e1ce400be221",
    "iPerUDT_train.conllu": "b857d0c948a4eab3b979696b555864430205563cb168ec1d9357149483490a73",
}


def lines(path):
    raw = path.read_bytes()
    if sha256(raw).hexdigest() != HASHES[path.name]:
        raise ValueError(f"Unexpected source: {path}")
    return raw.decode("utf-8").splitlines()


def families():
    # Productive spoken forms. Store the preferred half-spaced spelling.
    # A separate 3rd person singular is necessary for contracted stems.
    present = """
    تون:تونه دون:دونه خون:خونه مون:مونه بین:بینه رس:رسه
    زن:زنه کن:کنه شناس:شناسه گیر:گیره فرست:فرسته پرس:پرسه
    نویس:نویسه خر:خره فروش:فروشه ساز:سازه فهم:فهمه خند:خنده
    خور:خوره خواب:خوابه بر:بره کش:کشه افت:افته
    گذر:گذره گرد:گرده ریز:ریزه ذار:ذاره بند:بنده بخش:بخشه
    ترس:ترسه پر:پره پز:پزه چرخ:چرخه سپر:سپره
    باز:بازه پیچ:پیچه چین:چینه
    گ:گه ر:ره ش:شه د:ده
    """
    for pair in present.split():
        stem, third = pair.split(":")
        for ending in ("م", "ی", "", "یم", "ین", "ید", "ن", "ند"):
            word = stem + ending if ending else third
            for prefix in ("می", "نمی"):
                yield prefix + JOIN + word, 12
    past = """
    تونست خواست دونست کرد گفت دید شنید خرید خوند نوشت رسید خوابید
    اومد آورد رفت شد داد گرفت خورد فرستاد موند پرسید
    گذشت برد خندید برگشت ساخت فهمید گذاشت برداشت افتاد
    نشست بست شناخت رسوند ترسید بخشید فروخت زد
    کشید گشت
    """
    for stem in ("می", "نمی"):
        for form in ("ام", "ای", "اد", "ایم", "این", "ان", "ارم", "اری", "اره", "اریم", "ارین", "ارن"):
            yield stem + form, 8
    for stem in sorted(set(past.split())):
        for ending in ("م", "ی", "", "یم", "ید", "ین", "ن", "ند"):
            for prefix in ("", "ن", "می‌", "نمی‌"):
                if stem == "اومد" and prefix == "ن":
                    yield "نیومد" + ending, 8
                elif stem == "آورد" and prefix == "ن":
                    yield "نیاورد" + ending, 8
                else:
                    yield prefix + stem + ending, 7

    # Count nouns with plural and possessive forms. Do not generate freely
    # from arbitrary roots (e.g. proper names and mass nouns).
    nouns = """
    دوست همکار مشتری شاگرد معلم استاد مهمون مهمان همسایه
    دختر پسر برادر خواهر دایی رفیق همکلاسی هم‌تیمی بچه خانواده خاله عمه
    خونه خانه ماشین گوشی موبایل لپ‌تاپ تبلت کامپیوتر رایانه دستگاه هدفون
    کتاب دفتر کاغذ کیف مداد خودکار لباس کفش کلید کارت بلیت بلیط هدیه کادو
    روز شب صبح عصر ساعت هفته سال جلسه قرار برنامه کار پروژه سفارش
    پیام ایمیل عکس فیلم آهنگ ویدئو فایل پوشه نامه سند رسید فاکتور حساب
    تماس شماره سوال سؤال جواب پاسخ داستان خبر خاطره سفر خرید بازی کلاس
    جمله متن واژه کلمه لغت حرف غلط اشتباه پیشنهاد تغییر تنظیم گزینه دکمه
    صفحه زبان ترجمه نسخه کیبورد صفحه‌کلید رمز لینک آدرس نشانی
    خیابون خیابان مسیر شهر کشور فروشگاه مغازه رستوران بیمارستان مدرسه دانشگاه
    قطار پرواز هتل اتاق میز صندلی درخت گل گربه سگ دست چشم انگشت دندون
    """
    for noun in sorted(set(nouns.split())):
        yield noun, 10
        plural = noun + JOIN + "ها"
        yield plural, 6
        yield plural + "ی", 4
        yield plural + "یی", 3
        for ending in ("م", "ت", "ش", "مون", "تون", "شون", "مان", "تان", "شان"):
            colloquial = ending in ("مون", "تون", "شون")
            if len(ending) == 1 and noun.endswith(("ی", "و")):
                continue
            join = JOIN if noun.endswith("ه") else ""
            if ending in ("م", "ت", "ش") and noun.endswith("ه"):
                join += "ا"
            yield noun + join + ending, 4
            yield plural + ("" if colloquial else "ی") + ending, 5
    for word in """
    دیتابیس پایگاه‌داده نرم‌افزار سخت‌افزار میکروفون اینترنت
    اپلیکیشن برنامه‌نویسی برنامه‌نویس به‌روزرسانی راست‌چین چپ‌چین نیم‌فاصله
    واژه‌نامه آنلاین آفلاین دانلود آپلود تنظیمات پیام‌رسان ویس
    می‌خوام می‌خوای نمی‌خوام نمی‌خوای می‌خوان نمی‌خوان می‌خوانم نمی‌خوانم
    می‌خونم می‌خونیم می‌خوایم نمی‌خوایم می‌خواین نمی‌خواین می‌خواد نمی‌خواد
    کجایین چطورین چطوری خوبی خوبین خوبیم خوبید خوبم داداش رفیق مرسی
    باشه باشین ببخشین بفرمایین خداحافظی می‌بینمت می‌بینمتون نمی‌بینمت
    برگشتم بگو بگید بگین بفرست بفرستین لطفا فرداتون امروزتون شبتون
    صبحتون دستتون دستت مرسی ممنونم ممنونیم
    """.split():
        yield word, 18


def glide_index(entries, base):
    # Precompute endpoint buckets and path lengths for the default geometry.
    # This avoids scanning or decoding the expanded vocabulary on a swipe.
    rows = ("ضصقفغعهخحجچ", "شسیبلاتنمکگ", "ظطژزرذدپوث")
    points = {c: (x, y) for y, row in enumerate(rows) for x, c in enumerate(row)}
    aliases = str.maketrans("آأؤئ", "ااوی")
    buckets = defaultdict(list)
    for i, flat in enumerate(sorted(entries)):
        strength, canonical = entries[flat]
        if canonical in base:
            continue
        path = flat.translate(aliases)
        if not all(c in points for c in path):
            continue
        length = sum(math.dist(points[a], points[b]) for a, b in zip(path, path[1:]))
        if length == 0:
            continue
        # Sample four intermediate x coordinates. The iOS reader compares
        # these cheaply before decoding the spelling and doing path alignment.
        sample = bytearray()
        progress = 0.0
        for a,b in zip(path,path[1:]):
            step = math.dist(points[a],points[b])
            if not step:
                continue
            while len(sample) < 4:
                target = length * (5,9,14,18)[len(sample)] / 23
                if target > progress + step:
                    break
                x = points[a][0] + (target-progress) / step * (points[b][0]-points[a][0])
                sample.append(round(x * 20))
            progress += step
        assert len(sample) == 4
        buckets[path[0], path[-1]].append((-strength, i, round(length * 10), sample))
    index = bytearray()
    for (a, b), items in sorted(buckets.items()):
        index.extend(struct.pack("<HHI", ord(a), ord(b), len(items)))
        for _, i, length, sample in sorted(items):
            index.extend(struct.pack("<IH", i, length))
            index.extend(sample)
    return index


def build(lilak, iper, hazm, output):
    # Strength is a routing/ranking prior, never an invented corpus count.
    entries = {}
    def add(word, strength):
        word = word.translate(NORMALIZE)
        flat = word.replace(JOIN, "")
        if not (2 <= len(flat) <= 30 and WORD.fullmatch(word)):
            return
        prev = entries.get(flat)
        if prev is None or strength > prev[0]:
            entries[flat] = (strength, word)

    for row in lines(hazm):
        word, n, pos = row.split("\t")
        # Unattested spellings can be searched but never propose an edit.
        if len(word) >= 5 or int(n) > 0 or pos != "0":
            add(word, 0)
    for line in lines(lilak / "lexicon"):
        if not line.startswith("#"):
            add(line.split(",")[0], 2)
    for word in lines(lilak / "dic_users"):
        add(word, 1)
    for word, strength in families():
        add(word, strength)

    def preferred(word):
        strength, canonical = entries.get(word.replace(JOIN, ""), (0, word))
        return canonical if strength >= 3 else word

    words = Counter()
    pairs = defaultdict(Counter)
    for line in lines(iper):
        if line.startswith("# text = "):
            last = None
            for token in sequence(line[9:]):
                word = preferred(token) if token else None
                if word:
                    words[word] += 1
                    if last:
                        pairs[last][word] += 1
                last = word
    for word, count in words.items():
        add(word, min(255, 1 if count == 1 else 2 * count))

    chat = []
    for left, following in sorted(pairs.items()):
        for right, n in following.most_common(24):
            if n >= 2 and len(left) > 1 and len(right) > 1:
                chat.append(f"{left}\t{right}\t{n}\n")
    phrases = (ROOT / "scripts/fa_phrases.txt").read_text(encoding="utf-8").splitlines()
    for phrase in phrases:
        parts = phrase.split()
        assert 2 <= len(parts) <= 10
        for word in parts:
            add(word, 1)
    header = "".join(chat).encode()
    phrases = "\n".join(dict.fromkeys(phrases)).encode()
    base = set((ROOT / "Resources/fa.txt").read_text(encoding="utf-8").split())
    glide = glide_index(entries, base)
    records = bytearray()
    offsets = []
    for flat, (strength, spelling) in sorted(entries.items()):
        mask = pos = 0
        for letter in spelling:
            if letter == JOIN:
                mask |= 1 << pos
            else:
                pos += 1
        offsets.append(len(records))
        records.extend(struct.pack("<BI", strength, mask))
        records.extend(flat.encode())
    offsets.append(len(records))
    with output.open("wb") as stream:
        stream.write(struct.pack("<4sIIII", b"VKP3", len(entries), len(header), len(phrases), len(glide)))
        stream.write(header)
        stream.write(phrases)
        stream.write(glide)
        stream.write(struct.pack(f"<{len(offsets)}I", *offsets))
        stream.write(records)
    base = set((ROOT / "Resources/fa.txt").read_text().split())
    base.update(row.split("\t")[0] for row in (ROOT / "Resources/fa-context.tsv").read_text().splitlines())
    base = {w.replace(JOIN, "") for w in base}
    print(f"{len(entries)} keys, {len(set(entries)-base)} new, {len(base | entries.keys())} total")
    print(f"{len(set(w for w,_ in families()))} generated/curated forms, {len(words)} chat forms, {len(chat)} pairs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lilak", type=Path)
    parser.add_argument("iper", type=Path)
    parser.add_argument("hazm", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / "Resources/fa-vazhe.vkd")
    args = parser.parse_args()
    build(args.lilak / "src/data", args.iper / "iPerUDT_train.conllu", args.hazm, args.out)
