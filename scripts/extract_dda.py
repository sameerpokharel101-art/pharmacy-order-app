#!/usr/bin/env python3
"""
Resumable, rate-limited extractor for Nepal DDA Registered Drug Information.

Source: https://dams.dda.gov.np/manLogin/publicInfo1
Output:
  - dda_medicines.csv with columns:
      brand_name,strength,form,generic_api,manufacturer_name,source_status
  - dda_checkpoint.json (resumable per-prefix state + extracted records)
  - dda_manufacturer_aliases.json (raw DDA manufacturer variants -> normalized name)
  - dda_extract_report.json (summary counts, restrictions/errors observed)

Strict Scope:
  - Pricing / MRP / NPR fields from the portal are intentionally DISCARDED and
    never written to any output file.
"""

from __future__ import annotations

import argparse
import csv
import http.cookiejar
import json
import re
import string
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from html.parser import HTMLParser
from pathlib import Path
from typing import Dict, List, Optional, Tuple

PORTAL_URL = "https://dams.dda.gov.np/manLogin/publicInfo1"
DEFAULT_PREFIXES = list(string.ascii_lowercase) + list(string.digits)
CSV_COLUMNS = [
    "brand_name",
    "strength",
    "form",
    "generic_api",
    "manufacturer_name",
    "source_status",
]
PLACEHOLDER_VALUES = {
    "",
    "select manufacturer name",
    "select country",
    "n/a",
    "na",
    "null",
    "none",
    "\\n",
    "-",
}

LEGAL_SUFFIX_RE = re.compile(
    r"\b(private\s+limited|pvt\.?\s*ltd\.?|p\.?\s*ltd\.?|ltd\.?|limited|"
    r"inc\.?|llc|co\.?\s*ltd\.?|pharmaceuticals?|pharma|laboratories|labs?|"
    r"industries|india|nepal|bangladesh|pakistan|germany|france|italy|usa|uk)\b",
    re.IGNORECASE,
)


def clean_ws(value: str) -> str:
    value = value.replace("\xa0", " ").replace("\r", " ").replace("\n", " ")
    value = value.replace("\\N", " ").replace("\\n", " ")
    return re.sub(r"\s+", " ", value).strip()


def normalize_key(value: str) -> str:
    value = value.lower()
    value = re.sub(r"[®™©]", "", value)
    value = re.sub(r"[^a-z0-9]+", " ", value)
    return re.sub(r"\s+", " ", value).strip()


def normalize_manufacturer_display(raw: str) -> str:
    """Clean casing/punctuation while preserving a readable official name."""
    name = clean_ws(raw)
    name = name.strip(" ,;-./")
    if not name or name.lower() in PLACEHOLDER_VALUES:
        return "UNKNOWN MANUFACTURER"
    # Fix repeated spaces around hyphens/ampersands/dots
    name = re.sub(r"\s*&\s*", " & ", name)
    name = re.sub(r"\s*,\s*", ", ", name)
    name = re.sub(r"\s+\.", ".", name)
    name = re.sub(r"\bPVT\.?\s*LTD\.?\b", "Pvt. Ltd.", name, flags=re.I)
    name = re.sub(r"\bPRIVATE\s+LIMITED\b", "Pvt. Ltd.", name, flags=re.I)
    name = re.sub(r"\bLIMITED\b", "Ltd.", name, flags=re.I)
    name = re.sub(r"\bLTD\.?\b", "Ltd.", name, flags=re.I)
    # Title-case only ALL-CAPS names while keeping short acronyms (e.g., USV, NPL, FDC)
    letters = [c for c in name if c.isalpha()]
    if letters and all(c.isupper() for c in letters):
        tokens = []
        for tok in name.split(" "):
            stripped = tok.strip(".,()")
            if len(stripped) <= 4 and stripped.isalpha():
                # Keep abbreviations like USV, NPL, FDC, RPG, DJPL, KLM, GSK
                tokens.append(tok)
            elif tok in ("Pvt.", "Ltd."):
                tokens.append(tok)
            else:
                tokens.append(tok.capitalize())
        name = " ".join(tokens)
    name = re.sub(r"\bPvt\.?\s+Ltd\.+", "Pvt. Ltd.", name, flags=re.I)
    name = re.sub(r"\.{2,}", ".", name)
    return clean_ws(name)


def manufacturer_canonical_key(name: str) -> str:
    """Aggressive key for clustering legal-suffix variants of the same manufacturer."""
    s = normalize_key(name)
    s = LEGAL_SUFFIX_RE.sub(" ", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s or normalize_key(name)


def parse_manufacturer_lines(parts: List[str]) -> str:
    """
    DDA renders manufacturer cells in 2 formats:
      - Domestic (2 lines): [Manufacturer Name, Country]
      - Imported (3 lines): [Importer Name, Manufacturer Name, Country]
    """
    cleaned = [clean_ws(p).strip(" ,;-") for p in parts]
    cleaned = [p for p in cleaned if p and p.lower() not in PLACEHOLDER_VALUES]
    if not cleaned:
        return "UNKNOWN MANUFACTURER"
    if len(cleaned) >= 3:
        # [Importer, Manufacturer, Country]
        return cleaned[-2]
    if len(cleaned) == 2:
        # Usually [Manufacturer, Country] — guard against placeholder country/mfr
        if cleaned[1].lower() in PLACEHOLDER_VALUES:
            return cleaned[0]
        return cleaned[0]
    return cleaned[0]


def maybe_backfill_strength(strength: str, generic_api: str) -> str:
    s = clean_ws(strength)
    if s and s.upper() not in ("0", "0MG", "0 MG", "0ML", "0 ML", "-"):
        return s
    # If generic_api has a single clear strength token (e.g. "PANTOPRAZOLE 40 MG"),
    # use it rather than keeping a bogus "0MG".
    matches = re.findall(
        r"\b(\d+(?:\.\d+)?\s*(?:MG|MCG|GM|G|ML|IU|%|MEQ|W/V|W/W|V/V))\b",
        generic_api,
        flags=re.I,
    )
    if len(matches) == 1:
        return re.sub(r"\s+", "", matches[0]).upper()
    return "" if s.upper() in ("0", "0MG", "0 MG") else s


class DdaTableParser(HTMLParser):
    """Fast streaming HTML parser for the DDA w3-table-all drug result rows."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.in_table = False
        self.table_depth = 0
        self.in_tr = False
        self.in_td = False
        self.in_error_div = False
        self.error_messages: List[str] = []
        self._error_buf: List[str] = []

        self.in_div = False
        self.div_style = ""
        self.div_parts: List[str] = []
        self.current_row_divs: List[Tuple[str, List[str]]] = []
        self.rows: List[Dict[str, str]] = []

    def handle_starttag(self, tag: str, attrs: List[Tuple[str, Optional[str]]]) -> None:
        attr_map = {k.lower(): (v or "") for k, v in attrs}
        cls = attr_map.get("class", "")
        style = attr_map.get("style", "")

        if tag == "div" and not self.in_table and "color: red" in style.lower():
            self.in_error_div = True
            self._error_buf = []
            return

        if tag == "table" and "w3-table-all" in cls:
            self.in_table = True
            self.table_depth = 1
            return

        if self.in_table:
            if tag == "table":
                self.table_depth += 1
            elif tag == "tr":
                self.in_tr = True
                self.current_row_divs = []
            elif tag == "td" and self.in_tr:
                self.in_td = True
            elif tag == "div" and self.in_td:
                self.in_div = True
                self.div_style = style.lower()
                self.div_parts = [""]
            elif tag == "br" and self.in_div:
                self.div_parts.append("")

    def handle_endtag(self, tag: str) -> None:
        if self.in_error_div and tag == "div":
            msg = clean_ws("".join(self._error_buf))
            if msg:
                self.error_messages.append(msg)
            self.in_error_div = False
            return

        if not self.in_table:
            return

        if tag == "div" and self.in_div:
            parts = [clean_ws(p) for p in self.div_parts if clean_ws(p)]
            self.current_row_divs.append((self.div_style, parts))
            self.in_div = False
            self.div_style = ""
            self.div_parts = []
        elif tag == "td" and self.in_td:
            self.in_td = False
        elif tag == "tr" and self.in_tr:
            rec = self._extract_row(self.current_row_divs)
            if rec:
                self.rows.append(rec)
            self.in_tr = False
            self.current_row_divs = []
        elif tag == "table":
            self.table_depth -= 1
            if self.table_depth <= 0:
                self.in_table = False

    def handle_data(self, data: str) -> None:
        if self.in_error_div:
            self._error_buf.append(data)
        elif self.in_div and self.div_parts:
            self.div_parts[-1] += data

    def _extract_row(
        self, divs: List[Tuple[str, List[str]]]
    ) -> Optional[Dict[str, str]]:
        brand_name = ""
        strength = ""
        form = ""
        category = ""
        mfr_parts: List[str] = []
        generic_parts: List[str] = []

        for style, parts in divs:
            joined = clean_ws(" ".join(parts))
            if not joined:
                continue
            # STRICTLY discard any MRP / price / rate line!
            if "mrp" in joined.lower() or "(npr)" in joined.lower():
                continue

            if "color: #2e6da4" in style:
                brand_name = joined
            elif "float: right" in style and "font-size: 12px" in style:
                strength = joined
            elif "color: #800" in style:
                form = joined
            elif "color: darkslategray" in style:
                category = joined
            elif "font-style: italic" in style:
                mfr_parts = parts
            elif "font-size: 10px" in style:
                generic_parts = parts

        if not brand_name:
            return None

        generic_api = "; ".join(generic_parts)
        raw_mfr = parse_manufacturer_lines(mfr_parts)
        strength = maybe_backfill_strength(strength, generic_api)
        source_status = f"DDA: {category}" if category else "DDA"

        return {
            "brand_name": brand_name,
            "strength": strength,
            "form": form,
            "generic_api": generic_api,
            "raw_manufacturer": raw_mfr,
            "source_status": source_status,
        }


def build_opener() -> urllib.request.OpenerDirector:
    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    opener.addheaders = [
        (
            "User-Agent",
            "Mozilla/5.0 (compatible; NepalPharmacyOrderTool/1.0; +https://dams.dda.gov.np/)",
        ),
        ("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"),
        ("Accept-Language", "en-US,en;q=0.9"),
    ]
    return opener


def init_session(opener: urllib.request.OpenerDirector, timeout: int) -> None:
    req = urllib.request.Request(PORTAL_URL, method="GET")
    with opener.open(req, timeout=timeout) as resp:
        resp.read()


def fetch_prefix(
    opener: urllib.request.OpenerDirector,
    prefix: str,
    timeout: int,
    retries: int,
) -> Tuple[str, Optional[str]]:
    data = urllib.parse.urlencode({"brandname": prefix}).encode("utf-8")
    for attempt in range(1, retries + 1):
        try:
            req = urllib.request.Request(
                PORTAL_URL,
                data=data,
                method="POST",
                headers={
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Referer": PORTAL_URL,
                },
            )
            with opener.open(req, timeout=timeout) as resp:
                raw = resp.read()
                return raw.decode("utf-8", errors="replace"), None
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, OSError) as exc:
            err = f"attempt {attempt}/{retries} failed for '{prefix}': {exc}"
            print(f"  [warn] {err}", file=sys.stderr)
            if attempt < retries:
                time.sleep(min(15.0, 2.0 * (2 ** (attempt - 1))))
            else:
                return "", err
    return "", "unknown error"


def deduplicate_and_normalize(
    raw_rows: List[Dict[str, str]]
) -> Tuple[List[Dict[str, str]], Dict[str, str], Dict[str, int]]:
    """
    Cluster manufacturer variants using canonical key, pick the most frequent
    cleaned display name per cluster, build an alias table, and deduplicate rows.
    """
    cluster_counts: Dict[str, Counter[str]] = {}
    for row in raw_rows:
        disp = normalize_manufacturer_display(row["raw_manufacturer"])
        ckey = manufacturer_canonical_key(disp)
        cluster_counts.setdefault(ckey, Counter())[disp] += 1

    canonical_display: Dict[str, str] = {
        ckey: counts.most_common(1)[0][0]
        for ckey, counts in cluster_counts.items()
    }

    aliases: Dict[str, str] = {}
    for row in raw_rows:
        raw_m = clean_ws(row["raw_manufacturer"])
        disp = normalize_manufacturer_display(raw_m)
        ckey = manufacturer_canonical_key(disp)
        canon = canonical_display[ckey]
        raw_key = normalize_key(raw_m)
        if raw_key and canon != "UNKNOWN MANUFACTURER":
            aliases[raw_key] = canon
        disp_key = normalize_key(disp)
        if disp_key and canon != "UNKNOWN MANUFACTURER":
            aliases[disp_key] = canon

    seen = set()
    final_rows: List[Dict[str, str]] = []
    category_counts: Counter[str] = Counter()

    for row in raw_rows:
        disp = normalize_manufacturer_display(row["raw_manufacturer"])
        canon_mfr = canonical_display[manufacturer_canonical_key(disp)]
        clean_brand = clean_ws(row["brand_name"]).strip(" -") or clean_ws(row["brand_name"])
        out = {
            "brand_name": clean_brand,
            "strength": clean_ws(row["strength"]),
            "form": clean_ws(row["form"]),
            "generic_api": clean_ws(row["generic_api"]),
            "manufacturer_name": canon_mfr,
            "source_status": clean_ws(row["source_status"]),
        }
        dedup_key = (
            normalize_key(out["brand_name"]),
            normalize_key(out["strength"]),
            normalize_key(out["form"]),
            normalize_key(out["generic_api"]),
            normalize_key(out["manufacturer_name"]),
        )
        if dedup_key in seen:
            continue
        seen.add(dedup_key)
        final_rows.append(out)
        category_counts[out["source_status"]] += 1

    final_rows.sort(
        key=lambda r: (
            r["brand_name"].lower(),
            r["strength"].lower(),
            r["manufacturer_name"].lower(),
        )
    )
    return final_rows, dict(sorted(aliases.items())), dict(category_counts)


def save_json(path: Path, payload: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8")
    tmp.replace(path)


def main() -> int:
    parser = argparse.ArgumentParser(description="Extract Nepal DDA medicine list to CSV.")
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "assets" / "data",
        help="Directory for dda_medicines.csv and alias JSON",
    )
    parser.add_argument(
        "--checkpoint-dir",
        type=Path,
        default=Path(__file__).resolve().parent / ".checkpoints",
        help="Directory for resumable checkpoint JSON",
    )
    parser.add_argument(
        "--prefixes",
        type=str,
        default="".join(DEFAULT_PREFIXES),
        help="Characters/prefixes to query (default: a-z0-9)",
    )
    parser.add_argument("--delay", type=float, default=1.2, help="Seconds between requests")
    parser.add_argument("--timeout", type=int, default=45, help="HTTP timeout in seconds")
    parser.add_argument("--retries", type=int, default=3, help="Retries per prefix")
    parser.add_argument("--fresh", action="store_true", help="Ignore existing checkpoint")
    args = parser.parse_args()

    out_dir: Path = args.out_dir
    cp_file: Path = args.checkpoint_dir / "dda_checkpoint.json"
    out_dir.mkdir(parents=True, exist_ok=True)
    args.checkpoint_dir.mkdir(parents=True, exist_ok=True)

    prefixes = [ch for ch in args.prefixes.lower().strip()]

    if cp_file.exists() and not args.fresh:
        state = json.loads(cp_file.read_text(encoding="utf-8"))
        print(f"Resuming from checkpoint: {len(state['completed'])} prefixes done.")
    else:
        state = {
            "portal_url": PORTAL_URL,
            "completed": {},
            "errors": {},
            "portal_messages": {},
            "rows": [],
        }

    pending = [p for p in prefixes if p not in state["completed"]]
    if pending:
        opener = build_opener()
        print(f"Initializing session at {PORTAL_URL} ...")
        try:
            init_session(opener, args.timeout)
        except Exception as exc:
            print(f"[error] Could not reach portal: {exc}", file=sys.stderr)
            state["errors"]["_init"] = str(exc)
            save_json(cp_file, state)
            return 1

        for idx, prefix in enumerate(pending, 1):
            print(f"[{idx}/{len(pending)}] Querying prefix '{prefix}' ...", flush=True)
            html, err = fetch_prefix(opener, prefix, args.timeout, args.retries)
            if err:
                state["errors"][prefix] = err
                save_json(cp_file, state)
                continue

            tp = DdaTableParser()
            tp.feed(html)
            tp.close()

            if tp.error_messages:
                state["portal_messages"][prefix] = tp.error_messages

            state["rows"].extend(tp.rows)
            state["completed"][prefix] = len(tp.rows)
            state.get("errors", {}).pop(prefix, None)
            save_json(cp_file, state)
            print(
                f"  -> parsed {len(tp.rows)} rows "
                f"(cumulative raw: {len(state['rows'])})"
                + (f" | msg: {tp.error_messages}" if tp.error_messages else ""),
                flush=True,
            )
            if idx < len(pending):
                time.sleep(args.delay)

    final_rows, aliases, category_counts = deduplicate_and_normalize(state["rows"])

    csv_path = out_dir / "dda_medicines.csv"
    with csv_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=CSV_COLUMNS)
        writer.writeheader()
        writer.writerows(final_rows)

    alias_path = out_dir / "dda_manufacturer_aliases.json"
    save_json(alias_path, aliases)

    report = {
        "portal_url": PORTAL_URL,
        "completed_prefixes": len(state["completed"]),
        "total_prefixes_requested": len(prefixes),
        "raw_rows": len(state["rows"]),
        "deduplicated_rows": len(final_rows),
        "unique_manufacturers": len(
            {r["manufacturer_name"] for r in final_rows if r["manufacturer_name"]}
        ),
        "alias_entries": len(aliases),
        "category_counts": category_counts,
        "prefix_counts": state["completed"],
        "portal_messages": state["portal_messages"],
        "errors": state["errors"],
    }
    report_path = out_dir / "dda_extract_report.json"
    save_json(report_path, report)

    print("\n=== DDA EXTRACTION COMPLETE ===")
    print(f"Completed prefixes : {report['completed_prefixes']}/{report['total_prefixes_requested']}")
    print(f"Raw rows           : {report['raw_rows']}")
    print(f"Deduplicated rows  : {report['deduplicated_rows']}")
    print(f"Unique mfrs        : {report['unique_manufacturers']}")
    print(f"Categories         : {report['category_counts']}")
    print(f"Errors             : {len(report['errors'])}")
    print(f"CSV written to     : {csv_path}")
    print("\nFirst 10 rows:")
    for i, r in enumerate(final_rows[:10], 1):
        print(f"  {i}. {r}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
