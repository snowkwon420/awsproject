#!/usr/bin/env python3
"""docs/ 를 Obsidian 볼트로 단방향 동기화한다. (원본은 레포)

- 파일명에 EKS- 접두사를 붙여 볼트 안 다른 프로젝트 노트와 이름 충돌을 막는다
  (README.md 는 폴더 이름을 따서 EKS-index / EKS-troubleshooting-index 로 바꾼다)
- 문서 안의 마크다운 링크 (경로.md) 도 바뀐 파일명으로 고친다
- docs/_templates 는 복사하지 않는다
- 볼트에만 있는 EKS-* 파일은 지우지 않고 목록만 출력한다

사용: python3 scripts/sync-vault.py [--dry-run]
볼트 경로 변경: VAULT_EKS_DIR=/path/to/dir
"""
import os
import re
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SRC = REPO / "docs"
DST = Path(os.environ.get(
    "VAULT_EKS_DIR",
    Path.home() / "obsidian/snowkwon2.0/10_Projects/05.EKS",
))
PREFIX = "EKS-"
SKIP_DIRS = {"_templates"}

LINK_RE = re.compile(r"\]\((?!https?://)([^)#\s]+\.md)(#[^)]*)?\)")
TITLE_RE = re.compile(r'^title: "([^"]+)"', re.MULTILINE)


def dest_name(rel: Path) -> str:
    if rel.name == "README.md":
        parent = rel.parent.name
        return f"{PREFIX}{parent + '-' if parent else ''}index.md"
    return PREFIX + rel.name


def main() -> None:
    dry = "--dry-run" in sys.argv
    files = [p for p in SRC.rglob("*")
             if p.is_file() and not (set(p.relative_to(SRC).parts) & SKIP_DIRS)
             and p.name not in {".gitkeep", ".DS_Store"}]

    # 원본 상대 경로 → 볼트 상대 경로
    mapping = {}
    for p in files:
        rel = p.relative_to(SRC)
        mapping[rel] = rel.with_name(dest_name(rel)) if p.suffix == ".md" else rel

    written = set()
    for p in files:
        rel = p.relative_to(SRC)
        out = DST / mapping[rel]
        written.add(out)
        print(f"{'[dry] ' if dry else ''}{rel} -> {out.relative_to(DST)}")
        if dry:
            continue
        out.parent.mkdir(parents=True, exist_ok=True)
        if p.suffix != ".md":
            shutil.copy2(p, out)
            continue

        text = p.read_text(encoding="utf-8")

        def fix_link(m: re.Match) -> str:
            target = Path(os.path.normpath(rel.parent / m.group(1)))
            if target not in mapping:
                return m.group(0)
            new = os.path.relpath(mapping[target], mapping[rel].parent)
            return f"]({Path(new).as_posix()}{m.group(2) or ''})"

        text = LINK_RE.sub(fix_link, text)
        text = TITLE_RE.sub(lambda m: f'title: "{out.stem}"', text, count=1)
        out.write_text(text, encoding="utf-8")

    orphans = [p for p in DST.rglob(f"{PREFIX}*") if p.is_file() and p not in written]
    if orphans:
        print("\n볼트에만 있는 파일 (삭제하지 않음):")
        for p in orphans:
            print(f"  {p.relative_to(DST)}")


if __name__ == "__main__":
    main()
