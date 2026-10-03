"""Build the bundled GeoNames city fallback from cities15000.zip and admin1CodesASCII.txt."""
import argparse
import json
import zipfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("cities_zip", type=Path)
parser.add_argument("admin1", type=Path)
parser.add_argument("output", type=Path)
args = parser.parse_args()
regions = {row[0]: row[1] for line in args.admin1.read_text().splitlines() if len(row := line.split("\t")) >= 2}
with zipfile.ZipFile(args.cities_zip) as archive:
    lines = archive.read("cities15000.txt").decode().splitlines()
cities = []
for line in lines:
    row = line.split("\t")
    cities.append({"name": row[1], "aliases": list(dict.fromkeys([row[1], row[2], *row[3].split(",")])),
                   "countryCode": row[8], "province": regions.get(f"{row[8]}.{row[10]}", ""),
                   "latitude": float(row[4]), "longitude": float(row[5]), "population": int(row[14])})
args.output.write_text(json.dumps(cities, ensure_ascii=False, separators=(",", ":")))
print(f"Wrote {len(cities)} cities to {args.output}")
