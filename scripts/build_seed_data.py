#!/usr/bin/env python3
"""
Build normalized supplier/manufacturer seed data + shorthand alias table
and initial settlement priority rules for the Pharmacy Order Manager app.

Strict Scope: NO prices, rates, margins, discounts, or billing fields.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

# Raw user-provided supplier -> mapped companies list (all 16 suppliers preserved verbatim)
RAW_SUPPLIERS = [
    (
        "Babina Pharma Pvt. Ltd.",
        [
            "SUN", "Aristo", "Max Pharma", "Intas", "Syner Heal Pharma",
            "National Health Care", "Gama Trade", "Martin and Harris / Walter Bushnell",
            "Alive Pharmaceuticals", "Stallion Laboratories", "Wellness Q.E.D",
            "Panacea Biotech", "Win-Medicare", "Umedica", "USV",
        ],
    ),
    (
        "Pranisha Medicine Concern",
        ["Omnica", "Macleods"],
    ),
    (
        "Monika Pharma",
        [
            "Omnica", "Leben", "Quest", "NPL", "DJPL", "Omomegashree", "Microlab",
            "Apex", "Biogain", "Synoken Pharmaceutical", "Tablet India", "Glenmark",
            "Blue Cross", "Arya", "Amtech", "Samar Pharma", "Apple Pharma",
            "Cipla", "Alkem", "SR Drug", "National",
        ],
    ),
    (
        "Yunesh Drug Distributor",
        ["Medley", "Centaur", "Microlab", "DJPL", "Maruti", "Cipla"],
    ),
    (
        "S.T Pharmaceutical Pvt. Ltd.",
        [
            "Quest", "Arya", "Apex", "Everest", "Medley", "Time Pharma",
            "Win Medicare", "RPG Life", "NPL",
        ],
    ),
    (
        "Accurate Pharma",
        ["KLM"],
    ),
    (
        "Swarnim Pharma Enterprises",
        [
            "Abott", "Microlab", "Alkem", "Beximco", "Quest", "Maruti",
            "Bergen", "Centaur", "Shiv Pharma", "Magnus", "FDC Limited", "National",
        ],
    ),
    (
        "Rachana Medico Pharma",
        [
            "Siddartha", "Apex", "Ideal Pharma", "Arya", "Kore Health Care",
            "Zydus", "Omnica",
        ],
    ),
    (
        "Annapurna Medico Pharma",
        [
            "Time Pharma", "Quest", "Magnus", "NPL", "Spectra", "Arya",
            "Himalayan", "Panas", "National", "Glenmark", "Aristo", "Asian",
        ],
    ),
    (
        "Bandana Medicine Distributor",
        [
            "Aristo", "Ablowmed", "Aimil", "Asian", "Alkem", "Amtech", "Banlabs",
            "Baxilpharma", "Bhaskar", "Centaur", "Concept", "Charak", "Caviar",
            "Chandra", "CTL", "Curex", "Encure", "Elder", "Eastafrical", "Galpha",
            "Geno", "Grace", "Himalaya", "Indoco", "Indchemie", "Microlabs",
            "Medopharm", "Medmanor", "National", "Novagenetica", "Nepaldrg",
            "Otsira", "Ohm", "Ojas", "Gmed", "Rudradeo", "Siddartha", "Saga",
            "Samar", "Torent", "TTK", "Unique", "Vega", "Welex", "Yash", "Zandu",
            "Zifam", "Medlay", "Arrow", "Cipla", "Medrik", "Quest",
        ],
    ),
    (
        "Shrijana",
        [
            "Cipla", "Alkem", "Panacia", "Medopharm", "Ranbaxy (Sun)", "Acmi",
            "Lupin", "Aristo", "Cadila", "British Biology", "Abort (Nutrition)",
            "Lumous", "NPL", "Asian", "Novagenetica", "Apex", "Pulsar", "Lapen",
            "Magnus", "Biogain", "Kasturi", "Qmed", "Micro (Erox, Cardic)",
            "Samar", "Ojus", "Zandu", "Aadee", "Genetica", "Time", "Lily (Insulin)",
            "B.D", "Vasofix", "Jonson (Suture)", "Lamed", "Romsons", "Navadurga",
            "Glinmark", "DCI", "Bijaydee", "Orion", "Albert", "Ozone", "Lyka",
            "Winmedicare", "Modimondi", "Quest", "Solar", "Tabletindia", "GCG",
            "Meril", "Visc",
        ],
    ),
    (
        "Asia Pharma Link",
        [
            "Abhayrab", "Asian", "Aristo", "Acme", "Biogain", "B-Barun", "Cipla",
            "Eilly-Lilly", "DJPL", "D.K Group", "Dr.Reddy's", "Gufic",
            "Fresinus-Kabi", "Flamingo", "Glenmark", "Intas", "Magnus",
            "Modi-Mundi", "Microlabs", "Nepal Remedies", "Novagenetica",
            "Insu-Novo", "Omnica", "Panas", "Pfizer", "Quest", "Qmed", "Raptakos",
            "Romsn", "Spectra", "Sanofi", "Sun", "Tab-In Venus", "Troikaa",
            "Umedica", "Vega", "Win Medicare", "Yash Pharma",
        ],
    ),
    (
        "Dynamic Pharmaceutical",
        [
            "Abbott", "Alive", "Alkem (Bergen)", "Apex", "Aristo-Otsira", "Asian",
            "Arya", "Blue Cross", "Centaur", "Chemidrug", "CTI", "DJPL", "SKF",
            "Everest", "Florid", "Fleur", "Fourrts", "Franco-India", "Galpha",
            "Glenmark", "USV", "Torrent-All div.", "Indchemie", "Ipca", "Kasturi",
            "Lincoln", "Lomus", "Magnus", "Maruti", "Max", "Med-Manor", "Medley",
            "Meril", "Micro-Eros", "Micro-Nova", "Micro-Brown & Burk", "Micro-Labs",
            "Modi-Mundi", "Neon", "CRS", "NPL", "Lapen", "Nirlife", "Orion",
            "Panas", "Panacea", "Qmed", "Quest", "RPG", "Samar", "SR", "Time",
            "Vega", "Venus", "Win", "Yash", "Madrash", "Oregon",
        ],
    ),
    (
        "Himshree Pharma Pvt. Ltd.",
        [
            "Sun Pharma", "Intas", "FDC", "Allergan", "Abbott", "Cipla",
            "Cadilla", "RPG", "Glenmark (All Division)", "USV", "Alembic",
            "Walterbushnell", "Dr Reddys",
        ],
    ),
    (
        "Concept Medi Concern",
        [
            "Aadee", "Alkem", "Accord", "Arya", "Axa Saline", "Blue Cross",
            "Curex", "Devit Neutra", "Everest Parenteral", "Keva",
            "Fluer Himalayan", "Gufic", "Human Bio (Vaccine)", "Innovative",
            "Lapen", "Leben", "Lyka", "Lomus", "Magnus", "Madrash", "Neolife",
            "National (Main, Spectra, Maxima, Lumina, Status)", "Omnica", "Ohm",
            "Nova Derma", "Panas", "Quest", "QBD", "Royal Sasa", "Sasa Pharma",
            "SR Drug", "Valim America", "Regaliz Derma", "Pil Derma", "Nippon",
            "Spay",
        ],
    ),
    (
        "Sarang Pharma",
        ["Pharmonics Pharma"],
    ),
]

# Canonical name mapping for raw shorthand / typos in the supplier list
CANONICAL_MAP = {
    "sun": "Sun Pharma",
    "sun pharma": "Sun Pharma",
    "ranbaxy sun": "Sun Pharma",
    "abott": "Abbott",
    "abbott": "Abbott",
    "abort nutrition": "Abbott",
    "alkem": "Alkem",
    "alkem bergen": "Alkem",
    "aristo": "Aristo",
    "aristo otsira": "Aristo",
    "max": "Max Pharma",
    "max pharma": "Max Pharma",
    "alive": "Alive Pharmaceuticals",
    "alive pharmaceuticals": "Alive Pharmaceuticals",
    "national": "National Healthcare",
    "national health care": "National Healthcare",
    "national main spectra maxima lumina status": "National Healthcare",
    "martin and harris walter bushnell": "Walter Bushnell",
    "walterbushnell": "Walter Bushnell",
    "panacea": "Panacea Biotech",
    "panacea biotech": "Panacea Biotech",
    "panacia": "Panacea Biotech",
    "win": "Win-Medicare",
    "win medicare": "Win-Medicare",
    "winmedicare": "Win-Medicare",
    "microlab": "Micro Labs",
    "microlabs": "Micro Labs",
    "micro labs": "Micro Labs",
    "micro erox cardic": "Micro Labs",
    "micro eros": "Micro Labs",
    "micro nova": "Micro Labs",
    "micro brown burk": "Micro Labs",
    "tablet india": "Tablets India",
    "tabletindia": "Tablets India",
    "glenmark": "Glenmark",
    "glinmark": "Glenmark",
    "glenmark all division": "Glenmark",
    "samar": "Samar Pharma",
    "samar pharma": "Samar Pharma",
    "sr": "SR Drug",
    "sr drug": "SR Drug",
    "medley": "Medley",
    "medlay": "Medley",
    "time": "Time Pharma",
    "time pharma": "Time Pharma",
    "rpg": "RPG Life Sciences",
    "rpg life": "RPG Life Sciences",
    "fdc": "FDC",
    "fdc limited": "FDC",
    "siddartha": "Siddhartha",
    "siddhartha": "Siddhartha",
    "encure": "Emcure",
    "eastafrical": "East African",
    "medmanor": "Med Manor",
    "med manor": "Med Manor",
    "torent": "Torrent",
    "torrent all div": "Torrent",
    "yash": "Yash Pharma",
    "yash pharma": "Yash Pharma",
    "acmi": "Acme",
    "acme": "Acme",
    "cadila": "Cadila",
    "cadilla": "Cadila",
    "lumous": "Lomus",
    "lomus": "Lomus",
    "ojus": "Ojas",
    "ojas": "Ojas",
    "lily insulin": "Eli Lilly",
    "eilly lilly": "Eli Lilly",
    "b barun": "B. Braun",
    "jonson suture": "Johnson & Johnson",
    "romsons": "Romsons",
    "romsn": "Romsons",
    "bijaydee": "Bijaydeep",
    "modimondi": "Modi-Mundi",
    "modi mundi": "Modi-Mundi",
    "dr reddy s": "Dr. Reddy's",
    "dr reddys": "Dr. Reddy's",
    "fresinus kabi": "Fresenius Kabi",
    "insu novo": "Novo Nordisk",
    "tab in venus": "Venus Remedies",
    "venus": "Venus Remedies",
    "fleur": "Fleur Himalayan",
    "fluer himalayan": "Fleur Himalayan",
    "madrash": "Madras Pharma",
    "everest parenteral": "Everest Parenterals",
    "everest": "Everest",
    "pharmonics pharma": "Pharmonics Pharma",
    "klm": "KLM",
    "npl": "NPL",
    "djpl": "DJPL",
    "omnica": "Omnica",
    "quest": "Quest",
    "apex": "Apex",
    "arya": "Arya",
    "asian": "Asian",
    "magnus": "Magnus",
    "panas": "Panas",
    "usv": "USV",
    "intas": "Intas",
    "cipla": "Cipla",
    "biogain": "Biogain",
    "novagenetica": "Nova Genetica",
    "nepaldrg": "Nepal Drug",
}

# Extra shorthand / official DDA matching aliases per canonical manufacturer
EXTRA_ALIASES = {
    "Sun Pharma": [
        "sun", "sun pharma", "sun pharmaceutical", "sun pharmaceutical industries",
        "sun pharmaceuticals", "sun pharma laboratories", "ranbaxy", "ranbaxy laboratories",
    ],
    "Intas": [
        "intas", "intas pharma", "intas pharmaceuticals",
    ],
    "Pharmonics Pharma": [
        "pharmonics", "pharmonics pharma", "pharmonics pharmaceuticals",
        "pharmonics nepal",
    ],
    "NPL": [
        "npl", "nepal pharmaceuticals laboratory", "nepal pharmaceutical laboratory",
        "nepal pharmaceuticals lab", "nepal pharm lab",
    ],
    "DJPL": [
        "djpl", "deurali janta", "deurali janta pharmaceuticals",
    ],
    "Omnica": [
        "omnica", "omnica labs", "omnica laboratories",
    ],
    "Quest": [
        "quest", "quest pharma", "quest pharmaceuticals",
    ],
    "Apex": [
        "apex", "apex pharma", "apex pharmaceuticals",
    ],
    "Arya": [
        "arya", "arya pharmalab", "arya pharma", "arya pharmaceuticals",
    ],
    "Asian": [
        "asian", "asian pharma", "asian pharmaceuticals",
    ],
    "Magnus": [
        "magnus", "magnus pharma",
    ],
    "Panas": [
        "panas", "panas pharmaceuticals",
    ],
    "National Healthcare": [
        "national", "national health care", "national healthcare",
        "nhpl", "national healthcare pvt ltd",
    ],
    "Time Pharma": [
        "time", "time pharma", "time pharmaceuticals",
    ],
    "Samar Pharma": [
        "samar", "samar pharma", "samar pharmaceuticals",
    ],
    "Qmed": [
        "qmed", "q med", "qmed formulation", "qmed formulations",
    ],
    "Kasturi": [
        "kasturi", "kasturi pharma", "kasturi pharmaceuticals",
    ],
    "Biogain": [
        "biogain", "biogain remedies",
    ],
    "Lomus": [
        "lomus", "lumous", "lomus pharmaceuticals", "lomus pharma",
    ],
    "CTL": [
        "ctl", "ctl pharmaceuticals",
    ],
    "Curex": [
        "curex", "curex pharmaceuticals",
    ],
    "Nepal Remedies": [
        "nepal remedies", "nepal remedies ltd",
    ],
    "Chemidrug": [
        "chemidrug", "chemidrug industries",
    ],
    "Nova Genetica": [
        "novagenetica", "nova genetica", "nova genetica nepal",
    ],
    "SR Drug": [
        "sr", "sr drug", "sr drug laboratories", "sr drugs",
    ],
    "Alive Pharmaceuticals": [
        "alive", "alive pharma", "alive pharmaceuticals",
    ],
    "Everest": [
        "everest", "everest pharma", "everest pharmaceuticals",
    ],
    "Everest Parenterals": [
        "everest parenteral", "everest parenterals",
    ],
    "Simca": ["simca"],
    "Royal Sasa": ["royal sasa", "royal sasa nepal"],
    "Sasa Pharma": ["sasa", "sasa pharma", "sasa pharmaceuticals"],
    "Cipla": ["cipla", "cipla ltd", "cipla limited"],
    "Alkem": ["alkem", "alkem lab", "alkem labs", "alkem laboratories"],
    "Abbott": ["abbott", "abott", "abbott india", "abbott healthcare", "abort"],
    "Aristo": ["aristo", "aristo pharma", "aristo pharmaceuticals"],
    "Glenmark": ["glenmark", "glinmark", "glenmark pharmaceuticals"],
    "Micro Labs": ["microlab", "microlabs", "micro labs", "micro"],
    "USV": ["usv", "usv private", "usv pvt"],
    "FDC": ["fdc", "fdc ltd", "fdc limited"],
    "Zydus": ["zydus", "zydus cadila", "zydus lifesciences", "zydus healthcare"],
    "Cadila": ["cadila", "cadilla", "cadila pharmaceuticals", "cadila healthcare"],
    "Dr. Reddy's": ["dr reddy", "dr reddys", "dr. reddy's", "dr reddys laboratories"],
    "Lupin": ["lupin", "lupin limited", "lupin ltd"],
    "Macleods": ["macleods", "macleods pharmaceuticals"],
    "Torrent": ["torrent", "torent", "torrent pharmaceuticals"],
    "Alembic": ["alembic", "alembic pharmaceuticals"],
    "Ipca": ["ipca", "ipca laboratories"],
    "Blue Cross": ["blue cross", "blue cross laboratories"],
    "Centaur": ["centaur", "centaur pharmaceuticals"],
    "Medley": ["medley", "medlay", "medley pharmaceuticals"],
    "Win-Medicare": ["win medicare", "winmedicare", "win-medicare", "win"],
    "Panacea Biotech": ["panacea", "panacia", "panacea biotech"],
    "Walter Bushnell": ["walter bushnell", "walterbushnell", "martin and harris", "martin harris"],
    "RPG Life Sciences": ["rpg", "rpg life", "rpg life sciences"],
    "Tablets India": ["tablet india", "tabletindia", "tablets india"],
    "Indoco": ["indoco", "indoco remedies"],
    "Indchemie": ["indchemie", "indchemie health specialities"],
    "Galpha": ["galpha", "galpha laboratories"],
    "Geno": ["geno", "geno pharmaceuticals"],
    "Emcure": ["emcure", "encure", "emcure pharmaceuticals"],
    "Beximco": ["beximco", "beximco pharmaceuticals"],
    "Acme": ["acme", "acmi", "acme laboratories"],
    "Pfizer": ["pfizer", "pfizer limited"],
    "Sanofi": ["sanofi", "sanofi india", "sanofi healthcare"],
    "Allergan": ["allergan", "allergan india"],
    "Eli Lilly": ["eli lilly", "eilly lilly", "lily", "lilly"],
    "Novo Nordisk": ["novo nordisk", "insu novo"],
    "Fresenius Kabi": ["fresenius kabi", "fresinus kabi"],
    "B. Braun": ["b braun", "b. braun", "b-barun", "b barun"],
    "Johnson & Johnson": ["johnson", "johnson and johnson", "jonson"],
    "Troikaa": ["troikaa", "troikaa pharmaceuticals"],
    "Gufic": ["gufic", "gufic biosciences"],
    "Raptakos": ["raptakos", "raptakos brett"],
    "Umedica": ["umedica", "umedica laboratories"],
    "Lincoln": ["lincoln", "lincoln pharmaceuticals"],
    "Lyka": ["lyka", "lyka labs"],
    "Meril": ["meril", "meril life sciences"],
    "Modi-Mundi": ["modi mundi", "modimondi", "modi mundipharma"],
    "Vega": ["vega", "vega pharmaceuticals"],
    "Zandu": ["zandu", "zandu pharmaceutical"],
    "Himalaya": ["himalaya", "himalaya drug", "himalaya wellness"],
    "Charak": ["charak", "charak pharma"],
    "Aimil": ["aimil", "aimil pharmaceuticals"],
    "Banlabs": ["banlabs"],
    "Elder": ["elder", "elder pharmaceuticals"],
    "KLM": ["klm", "klm laboratories"],
    "Siddhartha": ["siddartha", "siddhartha", "siddhartha pharmaceuticals"],
    "Medopharm": ["medopharm"],
    "Med Manor": ["medmanor", "med manor", "med manor organics"],
    "Unique": ["unique", "unique pharmaceutical"],
    "TTK": ["ttk", "ttk healthcare"],
    "Fourrts": ["fourrts", "fourrts india"],
    "Franco-India": ["franco india", "franco-india"],
    "Leben": ["leben", "leben laboratories"],
    "Accord": ["accord", "accord healthcare"],
    "Neon": ["neon", "neon laboratories"],
    "Nirlife": ["nirlife"],
    "Orion": ["orion", "orion pharma"],
    "Romsons": ["romsons", "romsn"],
    "Amtech": ["amtech", "amtech med"],
    "Bhaskar": ["bhaskar", "bhaskar herbaceuticals"],
    "Aadee": ["aadee", "aadee remedies"],
    "Ohm": ["ohm", "ohm laboratories"],
    "Ojas": ["ojas", "ojus", "ojas pharma"],
    "Yash Pharma": ["yash", "yash pharma", "yash pharmaceuticals"],
    "Syner Heal Pharma": ["syner heal", "syner heal pharma", "synerheal"],
    "Stallion Laboratories": ["stallion", "stallion laboratories"],
    "Wellness Q.E.D": ["wellness qed", "wellness q e d"],
    "Max Pharma": ["max", "max pharma"],
    "Kore Health Care": ["kore health care", "kore healthcare"],
    "Ideal Pharma": ["ideal pharma", "ideal"],
    "Apple Pharma": ["apple pharma"],
    "Synoken Pharmaceutical": ["synoken", "synoken pharmaceutical"],
    "Shiv Pharma": ["shiv pharma"],
    "Bijaydeep": ["bijaydee", "bijaydeep", "bijaydeep pharmaceuticals"],
    "Navadurga": ["navadurga"],
    "Madras Pharma": ["madrash", "madras", "madras pharma"],
    "Spectra": ["spectra"],
    "Bergen": ["bergen"],
    "B.D": ["bd", "b d", "becton dickinson"],
    "Vasofix": ["vasofix"],
    "Abhayrab": ["abhayrab"],
    "Martin & Harris": ["martin and harris", "martin harris"],
    "Regaliz Derma": ["regaliz", "regaliz derma"],
    "Pil Derma": ["pil derma"],
    "Nova Derma": ["nova derma"],
    "Axa Saline": ["axa", "axa saline"],
    "Devit Neutra": ["devit neutra", "devit"],
}


def norm_key(value: str) -> str:
    s = value.lower()
    s = re.sub(r"[®™©]", "", s)
    s = re.sub(r"[^a-z0-9]+", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def canonicalize(raw: str) -> str:
    k = norm_key(raw)
    if k in CANONICAL_MAP:
        return CANONICAL_MAP[k]
    return raw.strip()


def main() -> int:
    manufacturers = set()
    aliases: dict[str, str] = {}
    suppliers_out = []

    for name, raw_companies in RAW_SUPPLIERS:
        linked = []
        seen_c = set()
        for raw_c in raw_companies:
            canon = canonicalize(raw_c)
            manufacturers.add(canon)
            aliases[norm_key(raw_c)] = canon
            aliases[norm_key(canon)] = canon
            if canon not in seen_c:
                linked.append(canon)
                seen_c.add(canon)

            # Special split for combined slash entry in Babina so both search cleanly
            if raw_c == "Martin and Harris / Walter Bushnell":
                manufacturers.add("Martin & Harris")
                aliases[norm_key("Martin and Harris")] = "Martin & Harris"
                aliases[norm_key("Martin & Harris")] = "Martin & Harris"
                if "Martin & Harris" not in seen_c:
                    linked.append("Martin & Harris")
                    seen_c.add("Martin & Harris")

        suppliers_out.append(
            {
                "name": name,
                "phone": "",
                "notes": "",
                "manufacturers": linked,
            }
        )

    for canon, alias_list in EXTRA_ALIASES.items():
        if canon in manufacturers:
            aliases[norm_key(canon)] = canon
            for a in alias_list:
                ak = norm_key(a)
                if ak:
                    aliases[ak] = canon

    payload = {
        "default_priority_supplier": "Shrijana",
        "initial_manufacturer_priorities": {
            "Pharmonics Pharma": ["Sarang Pharma"],
            "Intas": ["Babina Pharma Pvt. Ltd.", "Asia Pharma Link"],
            "Sun Pharma": ["Babina Pharma Pvt. Ltd.", "Himshree Pharma Pvt. Ltd."],
        },
        "suppliers": suppliers_out,
        "manufacturers": sorted(manufacturers),
        "aliases": dict(sorted(aliases.items())),
    }

    out_path = (
        Path(__file__).resolve().parent.parent / "assets" / "data" / "seed_suppliers.json"
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(
        json.dumps(payload, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(f"Wrote {out_path}")
    print(f"Suppliers     : {len(suppliers_out)}")
    print(f"Manufacturers : {len(manufacturers)}")
    print(f"Aliases       : {len(aliases)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
