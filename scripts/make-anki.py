#!/usr/bin/env python3
"""summary.md の「復習カード」の表から、cards.tsv と Anki 用の .apkg を作る。

使い方: python3 scripts/make-anki.py <lab-id>
  入力: src/content/handson/<lab-id>/summary.md の「## 復習カード」の表（| 問い | 答え |）
  出力: src/content/handson/<lab-id>/cards.tsv
        public/anki/<lab-id>.apkg（サイトから iPhone の Safari でダウンロードし、AnkiMobile で開く）
必要なもの: pip install genanki

カードの ID は lab-id と表の行番号（1, 2, 3…）から作る。問いや答えの文を直して作り直しても、
Anki 上では同じカードの「更新」として取り込まれ、復習の記録は残る。
そのため、カードの並べ替えや途中の行の削除はしない（不要になったカードは、その行の中身を差し替える）。
"""
import hashlib
import html
import pathlib
import re
import sys

import genanki

ROOT = pathlib.Path(__file__).resolve().parent.parent
DECK_ROOT = "インフラハンズオン"
MODEL_ID = 1734200001  # 変えると、取り込み済みのカードと別物として扱われる
MODEL = genanki.Model(
    MODEL_ID,
    "インフラハンズオン 一問一答",
    fields=[{"name": "問い"}, {"name": "答え"}, {"name": "出典"}],
    templates=[{
        "name": "カード",
        "qfmt": "{{問い}}",
        "afmt": "{{FrontSide}}<hr id=answer>{{答え}}<div class=src>{{出典}}</div>",
    }],
    css=".card{font-family:sans-serif;font-size:20px;text-align:left;line-height:1.6}"
        "code{background:#eee;padding:0 4px;border-radius:3px}"
        ".src{margin-top:1em;font-size:13px;color:#888}",
)


def md_inline(s: str) -> str:
    s = html.escape(s.replace("\\|", "|"), quote=False)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    return re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", s)


def read_cards(summary: pathlib.Path):
    text = summary.read_text(encoding="utf-8")
    section = text.split("## 復習カード", 1)[1]
    section = re.split(r"\n## ", section, maxsplit=1)[0]
    cards = []
    for line in section.splitlines():
        if not line.startswith("|") or re.match(r"^\|\s*-", line) or "| 問い |" in line:
            continue
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", line.strip())[1:-1]]
        if len(cells) == 2:
            cards.append(tuple(cells))
    return cards


def main():
    lab = sys.argv[1]
    lab_dir = ROOT / "src/content/handson" / lab
    cards = read_cards(lab_dir / "summary.md")
    if not cards:
        sys.exit("復習カードの表が見つかりません")

    (lab_dir / "cards.tsv").write_text(
        "".join(f"{q}\t{a}\n" for q, a in cards), encoding="utf-8")

    deck_id = 1_000_000_000 + int(hashlib.sha1(lab.encode()).hexdigest()[:7], 16)
    deck = genanki.Deck(deck_id, f"{DECK_ROOT}::{lab}")
    for n, (q, a) in enumerate(cards, start=1):
        deck.add_note(genanki.Note(
            model=MODEL, fields=[md_inline(q), md_inline(a), lab],
            guid=genanki.guid_for(lab, n)))
    out = ROOT / "public/anki" / f"{lab}.apkg"
    out.parent.mkdir(parents=True, exist_ok=True)
    genanki.Package(deck).write_to_file(str(out))
    print(f"{len(cards)} 枚 → {out.relative_to(ROOT)} / cards.tsv")


if __name__ == "__main__":
    main()
