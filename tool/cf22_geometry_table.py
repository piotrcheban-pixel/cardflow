"""CF-22: сводка геометрии «до/после» из логов harness-а.

Читает `evidence/cf22/shots-{before,after}.log` и пишет
`evidence/cf22/geometry-before-after.tsv`.
"""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "Redesign/audit/fixes/wave3/evidence/cf22"

GEO = re.compile(
    r"GEO\|(?P<phase>before|after)\|(?P<name>[^|]+)\|(?P<tag>[^|]+)\|(?P<rest>.*)"
)
KV = re.compile(r"(?P<key>[a-zA-Z]+)=(?P<value>-?\d+\.?\d*|inf|-inf)")


def parse(
    path: Path,
) -> tuple[dict[tuple[str, str], dict[str, float]], dict[str, str]]:
    out: dict[tuple[str, str], dict[str, float]] = {}
    tags: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        match = GEO.search(line)
        if not match:
            continue
        values: dict[str, float] = {}
        for kv in KV.finditer(match.group("rest")):
            raw = kv.group("value")
            values[kv.group("key")] = (
                float("inf")
                if raw == "inf"
                else float("nan")
                if raw == "-inf"
                else float(raw)
            )
        name = match.group("name")
        out[(match.group("phase"), name)] = values
        tags[name] = match.group("tag")
    return out, tags


def fmt(value: float | None) -> str:
    if value is None or value != value:
        return "-"
    return f"{value:.1f}"


def main() -> None:
    before, tags = parse(EVIDENCE / "shots-before.log")
    after, _ = parse(EVIDENCE / "shots-after.log")
    names = sorted({name for _, name in before} | {name for _, name in after})
    lines = [
        "scenario\tviewport\tscene\tbody\tcontent\t"
        "top_before\ttop_after\tbottom_before\tbottom_after\t"
        "scroll_before\tscroll_after"
    ]
    data = {**before, **after}
    for name in names:
        pre = data.get(("before", name), {})
        post = data.get(("after", name), {})
        source = post or pre
        lines.append(
            "\t".join(
                [
                    name,
                    tags.get(name, ""),
                    fmt(source.get("card")),
                    fmt(source.get("body")),
                    fmt(source.get("content")),
                    fmt(pre.get("top")),
                    fmt(post.get("top")),
                    fmt(pre.get("bottom")),
                    fmt(post.get("bottom")),
                    fmt(pre.get("maxScroll")),
                    fmt(post.get("maxScroll")),
                ]
            )
        )
    target = EVIDENCE / "geometry-before-after.tsv"
    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"written {target} rows={len(names)}")


if __name__ == "__main__":
    main()
