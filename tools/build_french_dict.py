#!/usr/bin/env python3
"""
Build the offline French-English dictionary & verb conjugation SQLite database
(`fr_immersion_dict.sqlite.gz`) for nhook français.

Sources (open-source):
  - WikDict French-English TEI XML (derived from Wiktionary, CC BY-SA 3.0)
    https://download.wikdict.com/dictionaries/tei/recommended/fra-eng.tei
  - Verbiste French verb & conjugation templates (GPL v2+)
    https://raw.githubusercontent.com/gauthier-th/conjugation-fr/master/verbs-fr.xml
    https://raw.githubusercontent.com/gauthier-th/conjugation-fr/master/conjugation-fr.xml

Usage:
    python tools/build_french_dict.py --out fr_immersion_dict.sqlite.gz
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import shutil
import sqlite3
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

WIKDICT_URL = "https://download.wikdict.com/dictionaries/tei/recommended/fra-eng.tei"
FREEDICT_FALLBACK_URL = (
    "https://raw.githubusercontent.com/freedict/fd-dictionaries/master/fra-eng/fra-eng.tei"
)
VERBS_URL = "https://raw.githubusercontent.com/gauthier-th/conjugation-fr/master/verbs-fr.xml"
CONJ_URL = "https://raw.githubusercontent.com/gauthier-th/conjugation-fr/master/conjugation-fr.xml"

PERSONS_6 = ["je", "tu", "il/elle", "nous", "vous", "ils/elles"]
PERSONS_IMP = ["tu", "nous", "vous"]
PERSONS_PP = ["masc. sg.", "masc. pl.", "fém. sg.", "fém. pl."]

TENSE_LABELS = {
    ("indicative", "present"): ("Présent", PERSONS_6),
    ("indicative", "imperfect"): ("Imparfait", PERSONS_6),
    ("indicative", "future"): ("Futur simple", PERSONS_6),
    ("indicative", "simple-past"): ("Passé simple", PERSONS_6),
    ("conditional", "present"): ("Conditionnel présent", PERSONS_6),
    ("subjunctive", "present"): ("Subjonctif présent", PERSONS_6),
    ("subjunctive", "imperfect"): ("Subjonctif imparfait", PERSONS_6),
    ("imperative", "imperative-present"): ("Impératif", PERSONS_IMP),
    ("participle", "present-participle"): ("Participe présent", [""]),
    ("participle", "past-participle"): ("Participe passé", PERSONS_PP),
}


def download_file(url: str, dest: Path) -> None:
    print(f"Downloading {url} ...")
    req = urllib.request.Request(url, headers={"User-Agent": "nhook-francais-dict-builder/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, open(dest, "wb") as out:
        shutil.copyfileobj(resp, out)
    print(f"  -> {dest.stat().st_size / (1024 * 1024):.2f} MB")


def local_name(tag: str) -> str:
    if "}" in tag:
        return tag.split("}", 1)[1]
    return tag


def parse_tei_entries(tei_path: Path) -> dict[str, dict]:
    """Stream-parses a TEI dictionary file into {lowercase_word: {ipa, pos, gender, defs}}."""
    print(f"Parsing TEI dictionary {tei_path.name} ...")
    entries: dict[str, dict] = {}

    for event, elem in ET.iterparse(str(tei_path), events=("end",)):
        if local_name(elem.tag) != "entry":
            continue

        orth = ""
        ipa = ""
        pos = ""
        gender = ""
        defs: list[str] = []

        for child in elem:
            cname = local_name(child.tag)
            if cname == "form":
                for fc in child:
                    fname = local_name(fc.tag)
                    if fname == "orth" and not orth:
                        orth = (fc.text or "").strip()
                    elif fname == "pron" and not ipa:
                        ipa = (fc.text or "").strip()
            elif cname == "gramGrp":
                for gc in child:
                    gname = local_name(gc.tag)
                    if gname == "pos" and not pos:
                        pos = (gc.text or "").strip()
                    elif gname == "gen" and not gender:
                        gender = (gc.text or "").strip()
            elif cname == "sense":
                for sc in child.iter():
                    if local_name(sc.tag) in ("quote", "def"):
                        text = "".join(sc.itertext()).strip()
                        if text and text not in defs:
                            defs.append(text)
                            if len(defs) >= 8:
                                break

        elem.clear()

        if not orth or not defs:
            continue
        key = orth.lower()
        existing = entries.get(key)
        if existing is None:
            entries[key] = {
                "word": orth,
                "ipa": ipa,
                "pos": pos,
                "gender": gender,
                "defs": defs[:8],
            }
        else:
            if not existing["ipa"] and ipa:
                existing["ipa"] = ipa
            if not existing["pos"] and pos:
                existing["pos"] = pos
            if not existing["gender"] and gender:
                existing["gender"] = gender
            for d in defs:
                if d not in existing["defs"] and len(existing["defs"]) < 10:
                    existing["defs"].append(d)

    print(f"  -> Parsed {len(entries):,} dictionary entries.")
    return entries


def parse_verbiste(verbs_path: Path, conj_path: Path):
    print("Parsing Verbiste templates & verbs ...")
    conj_tree = ET.parse(str(conj_path))
    templates: dict[str, dict[tuple[str, str], list[list[str]]]] = {}

    for tmpl in conj_tree.getroot().findall("template"):
        name = tmpl.attrib.get("name", "")
        if not name:
            continue
        t_data: dict[tuple[str, str], list[list[str]]] = {}
        for mood_elem in tmpl:
            mood = mood_elem.tag
            for tense_elem in mood_elem:
                tense = tense_elem.tag
                if (mood, tense) not in TENSE_LABELS:
                    continue
                persons: list[list[str]] = []
                for p_elem in tense_elem.findall("p"):
                    forms = [(i_elem.text or "") for i_elem in p_elem.findall("i")]
                    persons.append(forms)
                t_data[(mood, tense)] = persons
        templates[name] = t_data

    verbs_tree = ET.parse(str(verbs_path))
    verbs: list[tuple[str, str]] = []
    for v_elem in verbs_tree.getroot().findall("v"):
        inf = (v_elem.findtext("i") or "").strip().lower()
        tmpl_name = (v_elem.findtext("t") or "").strip()
        if inf and tmpl_name in templates:
            verbs.append((inf, tmpl_name))

    print(f"  -> Parsed {len(templates)} templates and {len(verbs):,} French verbs.")
    return templates, verbs


def build_database(out_gz: Path, use_wikdict: bool = True) -> None:
    with tempfile.TemporaryDirectory(prefix="nhook_dict_") as tmp:
        tmp_dir = Path(tmp)
        tei_path = tmp_dir / "fra-eng.tei"
        verbs_path = tmp_dir / "verbs-fr.xml"
        conj_path = tmp_dir / "conjugation-fr.xml"

        try:
            download_file(WIKDICT_URL if use_wikdict else FREEDICT_FALLBACK_URL, tei_path)
        except Exception as exc:
            print(f"Primary TEI download failed ({exc}), trying fallback...")
            download_file(FREEDICT_FALLBACK_URL, tei_path)

        download_file(VERBS_URL, verbs_path)
        download_file(CONJ_URL, conj_path)

        entries = parse_tei_entries(tei_path)
        templates, verbs = parse_verbiste(verbs_path, conj_path)

        db_path = tmp_dir / "fr_immersion_dict.sqlite"
        conn = sqlite3.connect(str(db_path))
        cur = conn.cursor()
        cur.executescript(
            """
            PRAGMA journal_mode = OFF;
            PRAGMA synchronous = OFF;
            CREATE TABLE meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            CREATE TABLE entries (
                word TEXT PRIMARY KEY,
                display_word TEXT NOT NULL,
                ipa TEXT NOT NULL DEFAULT '',
                pos TEXT NOT NULL DEFAULT '',
                gender TEXT NOT NULL DEFAULT '',
                definitions_json TEXT NOT NULL
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                pos TEXT NOT NULL DEFAULT 'verb',
                grammar_tag TEXT NOT NULL
            );
            CREATE TABLE conjugations (
                lemma TEXT PRIMARY KEY,
                template_name TEXT NOT NULL DEFAULT '',
                table_json TEXT NOT NULL
            );
            """
        )

        print("Inserting dictionary entries ...")
        cur.executemany(
            "INSERT OR REPLACE INTO entries (word, display_word, ipa, pos, gender, definitions_json) VALUES (?, ?, ?, ?, ?, ?)",
            [
                (
                    key,
                    val["word"],
                    val["ipa"],
                    val["pos"],
                    val["gender"],
                    json.dumps(val["defs"], ensure_ascii=False),
                )
                for key, val in entries.items()
            ],
        )

        print("Generating French verb conjugations & inflection index ...")
        infl_batch: list[tuple[str, str, str, str]] = []
        conj_batch: list[tuple[str, str, str]] = []
        total_infl = 0

        for inf, tmpl_name in verbs:
            if ":" in tmpl_name:
                _, termination = tmpl_name.split(":", 1)
            else:
                termination = ""

            if termination and inf.endswith(termination):
                stem = inf[: len(inf) - len(termination)]
            else:
                stem = inf

            t_data = templates[tmpl_name]
            table_for_verb: dict[str, list[str]] = {}
            seen_infl_for_verb: set[tuple[str, str]] = set()

            for (mood, tense), persons in t_data.items():
                tense_label, person_labels = TENSE_LABELS[(mood, tense)]
                tense_forms: list[str] = []

                for idx, endings in enumerate(persons):
                    p_label = person_labels[idx] if idx < len(person_labels) else ""
                    if not endings:
                        tense_forms.append("—")
                        continue
                    primary = stem + endings[0]
                    tense_forms.append(primary)
                    for ending in endings:
                        form = (stem + ending).strip().lower()
                        if not form:
                            continue
                        tag = f"{tense_label} • {p_label}" if p_label else tense_label
                        pair = (form, tag)
                        if pair not in seen_infl_for_verb:
                            seen_infl_for_verb.add(pair)
                            infl_batch.append((form, inf, "verb", tag))

                table_for_verb[tense_label] = tense_forms

            conj_batch.append((inf, tmpl_name, json.dumps(table_for_verb, ensure_ascii=False)))

            if len(infl_batch) >= 25000:
                cur.executemany(
                    "INSERT INTO inflections (form, lemma, pos, grammar_tag) VALUES (?, ?, ?, ?)",
                    infl_batch,
                )
                total_infl += len(infl_batch)
                infl_batch.clear()

        if infl_batch:
            cur.executemany(
                "INSERT INTO inflections (form, lemma, pos, grammar_tag) VALUES (?, ?, ?, ?)",
                infl_batch,
            )
            total_infl += len(infl_batch)
            infl_batch.clear()

        cur.executemany(
            "INSERT OR REPLACE INTO conjugations (lemma, template_name, table_json) VALUES (?, ?, ?)",
            conj_batch,
        )

        print("Creating indexes & vacuuming ...")
        cur.execute("CREATE INDEX idx_inflections_form ON inflections(form)")
        cur.executemany(
            "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)",
            [
                ("version", "1"),
                ("entry_count", str(len(entries))),
                ("verb_count", str(len(conj_batch))),
                ("inflection_count", str(total_infl)),
                ("license", "WikDict/Wiktionary CC BY-SA 3.0 + Verbiste GPL v2+"),
            ],
        )
        conn.commit()
        cur.execute("VACUUM")
        conn.close()

        raw_mb = db_path.stat().st_size / (1024 * 1024)
        print(
            f"Built SQLite DB ({raw_mb:.2f} MB): "
            f"{len(entries):,} entries, {len(conj_batch):,} verbs, {total_infl:,} inflections."
        )

        out_gz.parent.mkdir(parents=True, exist_ok=True)
        with open(db_path, "rb") as src, gzip.open(out_gz, "wb", compresslevel=9) as dst:
            shutil.copyfileobj(src, dst)
        gz_mb = out_gz.stat().st_size / (1024 * 1024)
        print(f"Compressed -> {out_gz} ({gz_mb:.2f} MB)")


def main() -> int:
    parser = argparse.ArgumentParser(description="Build nhook français offline dictionary DB.")
    parser.add_argument(
        "--out",
        default="fr_immersion_dict.sqlite.gz",
        help="Output .sqlite.gz file path",
    )
    parser.add_argument(
        "--freedict-only",
        action="store_true",
        help="Use smaller FreeDict TEI instead of WikDict",
    )
    args = parser.parse_args()
    build_database(Path(args.out), use_wikdict=not args.freedict_only)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
