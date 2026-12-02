"""Import EOS client credentials from a KEY=VALUE text file into config/eos_credentials.cfg.

Usage (from the project root):
    python tools/import_eos_credentials.py <path-to-text-file>

Accepted keys (case-insensitive, optional EOS_ prefix):
    PRODUCT_ID, SANDBOX_ID, DEPLOYMENT_ID, CLIENT_ID, CLIENT_SECRET
Other keys are ignored. Values are never printed. The output file is gitignored.
"""
import os
import re
import sys

KEYS = ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "config", "eos_credentials.cfg")


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    values = {}
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        for line in f:
            m = re.match(r"^\s*(?:EOS_)?([A-Za-z_]+)\s*[:=]\s*(.*?)\s*$", line, re.IGNORECASE)
            if m and m.group(1).lower() in KEYS:
                values[m.group(1).lower()] = m.group(2).strip().strip('"')
    missing = [k for k in KEYS if not values.get(k)]
    if missing:
        print("Not imported. Missing or empty: " + ", ".join(missing))
        return 1
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("; Real EOS credentials. Gitignored - never commit or share this file.\n[eos]\n")
        for k in KEYS:
            f.write('%s="%s"\n' % (k, values[k].replace('"', "")))
    print("Imported 5 values into config/eos_credentials.cfg (values not shown).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
