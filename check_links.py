#!/usr/bin/env python3
"""Проверка ссылок и картинок в собранных документах: check_links.py <папка|файл.md> ..."""
import re
import sys
import urllib.parse
from pathlib import Path

import yaml

from bitloom import split_embedded

CODE = re.compile(r"^(```|~~~).*?^\1[ \t]*$|`[^`\n]*`", re.M | re.S)
LINK = re.compile(r"\]\(\s*(<[^>]*>|[^()\s]*(?:\([^()\s]*\)[^()\s]*)*)(?:\s+\"[^\"]*\")?\s*\)"
                  r"|<(?:a|img)\b[^>]*?\s(?:href|src)=\"([^\"]*)\"")
cache = {}


def anchors(md):
    """id из HTML и имена заголовков в том виде, как их строит GitHub."""
    if md not in cache:
        text = md.read_text(encoding="utf-8")
        found = set(re.findall(r"<a\s+(?:id|name)=\"([^\"]+)\"", text))
        seen = {}
        text = re.sub(r"^(```|~~~).*?^\1[ \t]*$", "", text, flags=re.M | re.S)
        for title in re.findall(r"^#{1,6}[ \t]+(.*?)[ \t#]*$", text, re.M):
            title = re.sub(r"<[^>]+>|\[([^\]]*)\]\([^)]*\)", lambda m: m.group(1) or "", title)
            slug = re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")
            n = seen.get(slug, 0)
            seen[slug] = n + 1
            found.add(f"{slug}-{n}" if n else slug)
        cache[md] = found
    return cache[md]


def check(md):
    text = md.read_text(encoding="utf-8")
    text = CODE.sub(lambda m: "\n" * m.group(0).count("\n"), text)     # номера строк сохраняются
    for m in LINK.finditer(text):
        url = (m.group(1) or m.group(2) or "").strip("<>")
        if not url or re.match(r"[a-zA-Z][\w+.-]+:|//", url):
            continue
        path, _, anchor = url.partition("#")
        target = md.parent / urllib.parse.unquote(path.split("?")[0]) if path else md
        line = text.count("\n", 0, m.start()) + 1
        if not target.exists():
            yield f"{md}:{line}: нет файла: {url}"
        elif anchor and target.suffix == ".md" and urllib.parse.unquote(anchor) not in anchors(target):
            yield f"{md}:{line}: нет якоря: {url}"


def duplicates(src=Path("src")):
    """Встроенные сущности разных документов пишут в общую gen/: имена в проекте должны быть разными."""
    for project in sorted(src.glob("*/")):
        where = {}
        for f in sorted(project.rglob("*")):
            if f.suffix not in (".md", ".yaml", ".yml") or "gen" in f.parts or f.name == "bitloom.yaml":
                continue
            text = f.read_text(encoding="utf-8")
            if f.suffix == ".md":
                text = split_embedded(text)[1]
            try:
                for doc in yaml.safe_load_all(text):
                    if isinstance(doc, dict) and "name" in doc:
                        where.setdefault(str(doc["name"]), []).append(f)
            except yaml.YAMLError:
                pass                                  # об этом сообщит сборка
        for name, found in where.items():
            if len(found) > 1 and any(f.suffix == ".md" for f in found):
                yield f"{found[-1]}: имя '{name}' уже занято в {found[0]}"


files = []
for arg in map(Path, sys.argv[1:] or ["out"]):
    if not arg.exists():
        sys.exit(f"не найдено: {arg}")
    files += sorted(arg.rglob("*.md")) if arg.is_dir() else [arg]
broken = [msg for f in files for msg in check(f)]
broken += duplicates()
print("\n".join(broken + [f"проверено файлов: {len(files)}, проблем: {len(broken)}"]))
sys.exit(1 if broken else 0)