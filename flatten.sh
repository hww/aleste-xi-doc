#!/usr/bin/env bash
# Переносит src/<проект>/docs/* в src/<проект>/. Запускать из корня репозитория.
# docs/gen удаляется (генерируется заново). Если имя занято файлом с другим
# содержимым, проект не трогается целиком: разберите конфликт и запустите снова.
set -euo pipefail
shopt -s nullglob dotglob
status=0

for d in src/*/docs; do
    p=${d%/docs}
    conflicts=()
    for f in "$d"/*; do
        t=$p/${f##*/}
        [[ ${f##*/} == gen || ! -e $t ]] || cmp -s "$f" "$t" || conflicts+=("${f##*/}")
    done
    if ((${#conflicts[@]})); then
        echo "ПРОПУЩЕН $p, конфликт имён: ${conflicts[*]}"
        status=1
        continue
    fi
    rm -rf "$d/gen"
    for f in "$d"/*; do
        t=$p/${f##*/}
        if [[ -e $t ]]; then rm "$f"                        # точная копия
        elif [[ -n $(git ls-files -- "$f" 2>/dev/null) ]]; then git mv "$f" "$t"
        else mv "$f" "$t"
        fi
    done
    [[ ! -d $d ]] || rmdir "$d"
    echo "OK $p"
done

echo "--- проверьте эти ссылки и пути вручную:"
grep -rnE '\]\(\.\./|src/[^/ ]+/docs|\]\([^)]*docs/' . \
    --include='*.md' --include='*.yaml' --include='*.yml' --include='*.html' --include='*.py' \
    --exclude-dir=out --exclude-dir=.git --exclude=buildex.py || true
exit $status