"""Refresh the public school table using DD Builder's verified companion."""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT / "src/scripts/DD/MudSchool.lua"
BEGIN = "-- Begin published school\n"
END = "-- End published school"
DIRS = {d: d[0] for d in ("north", "east", "south", "west", "up", "down")}
DIRS["enter portal"] = "portal"


def table(directory):
    digest = hashlib.sha256((directory / "school.map").read_bytes()).hexdigest()
    data = json.loads((directory / f"school.{digest}.starter.json").read_bytes())
    if data["Drawing"] != digest or data["Version"] != 1:
        raise ValueError("Wrong school export")
    ids = sorted(set(range(3700, 3738)) - {3727})
    if [r["Id"] for r in data["Rooms"]] != ids:
        raise ValueError("Check the school roster")
    exits = {n: {} for n in ids}
    doors = {}
    portals = {}
    for e in data["Exits"]:
        n, d, to = e["From"], DIRS[e["Command"]], e["To"]
        if d in exits[n] or (to not in ids and (n, d, to) != (3725, "d", None)):
            raise ValueError("Unexpected route")
        if d == "portal":
            portals[n] = to
        exits[n][d] = to
        if e["Door"]:
            doors.setdefault(n, {})[d] = int(e["Door"])
    if (portals != {3710: 3711, 3723: 3724, 3737: 3725} or len(data["Exits"]) != 80
            or exits[3725]["d"] is not None or doors[3722]["n"] != 3
            or sum(map(len, doors.values())) != 21):
        raise ValueError("Review the doors and portals")

    def fields(values):
        return "{" + ", ".join(f"{k} = {v}" for k, v in values.items() if v is not None) + "}"

    def quote(text):
        if not text.isascii() or any(ord(c) < 32 for c in text):
            raise ValueError("Review label encoding")
        return json.dumps(text)

    lines = [f'local revision = "{data["Revision"]}"', f'local digest = "{digest}"', "local rooms = {"]
    for r in data["Rooms"]:
        n = r["Id"]
        row = [r["X"], r["Y"], r["Level"], quote(r["Name"]), fields(exits[n]), r["Sector"], quote(r["ShortLandmark"])]
        lines.append(f'        [{n}] = ' + "{" + ", ".join(map(str, row)) + "},")
    lines.extend(["}", "local doors = {"])
    lines.extend(f"        [{n}] = {fields(values)}," for n, values in sorted(doors.items()))
    return "\n".join(lines + ["}", ""])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exports", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    before = LUA.read_text(encoding="utf8")
    head, rest = before.split(BEGIN)
    _, tail = rest.split(END)
    updated = head + BEGIN + table(args.exports) + END + tail
    if args.check:
        if before != updated:
            raise SystemExit("Regenerate the public school table")
    else:
        LUA.write_bytes(updated.encode("utf8"))
