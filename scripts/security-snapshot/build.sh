#!/bin/bash
# Builds the clean snapshot in /tmp/snap from gidc-utilities commits.
set -euo pipefail
R=${R:-$(git rev-parse --show-toplevel)}; S=${S:-/tmp/snap}; H=$(cd "$(dirname "$0")" && pwd)
rm -rf $S; mkdir -p $S
cd $R
MAN=$S/SOURCES.tsv; printf "path\tfrom_commit\thow_chosen\n" > $MAN
newest() { git log --all -1 --format=%H -- "$1"; }
take() { # take <commit> <repo path> <dest path> <why>
  local c=$1 p=$2 d=$3 why=$4
  mkdir -p "$S/$d"
  git archive "$c" "$p" | tar -x -C /tmp/work/x --strip-components=0 2>/dev/null || true
}
copydir() { # copydir commit srcdir destdir why
  local c=$1 src=$2 dst=$3 why=$4
  rm -rf /tmp/work/x; mkdir -p /tmp/work/x
  git archive "$c" "$src" | tar -x -C /tmp/work/x
  mkdir -p "$S/$dst"; cp -a /tmp/work/x/$src/. "$S/$dst/"
  printf "%s\t%s\t%s\n" "$dst" "${c:0:12}" "$why" >> $MAN
}
copyfile() { local c=$1 src=$2 dst=$3 why=$4
  mkdir -p "$(dirname "$S/$dst")"; git show "$c:$src" > "$S/$dst"
  printf "%s\t%s\t%s\n" "$dst" "${c:0:12}" "$why" >> $MAN
}
LIVE="live commit recorded by Cloudflare"
copydir fe3254da36257b5c82a7a1a457b9baeff1808d71 measurement-app apps/quotation-utility "$LIVE (measurement.gidc.ca)"
copydir 28cd37d46cbf2e304ed449e9321411a920426c29 dealer-portal apps/dealer-portal "$LIVE (dealers.gidc.ca)"
copydir a7376f092e10a78924f4f3749473f3554e6c6fec tools-site apps/tools-site "$LIVE (tools.gidc.ca)"
copydir 8a7e1e1ec270ab70cea6e636a855085256521740 final-measure apps/final-measure "$LIVE (finalmeasure.gidc.ca)"
# Supabase functions
while IFS=$'\t' read kind name commit; do
  if [ "$kind" = function ]; then copydir $commit supabase/functions/$name supabase/functions/$name "live install recorded in Supabase"
  else
    case "$name" in sql/data/*|sql/fixes/*|sql/oneoff/*|sql/checks/install-customer-emails.sql) [ "$name" = sql/fixes/jobs-close-open-rules.sql ] || continue;; esac
    copyfile $commit $name $name "live install recorded in Supabase"
  fi
done < $H/installlog.tsv
for fn in $(cat $H/unrecorded-fns.txt); do
  c=$(newest supabase/functions/$fn); copydir $c supabase/functions/$fn supabase/functions/$fn "newest in repo (installed by hand, not recorded)"
done
# Other SQL files: newest version across branches, no data or one off customer fixes
for f in $(git log --all --format= --name-only -- 'sql/*.sql' 'sql/checks/*.sql' | sort -u); do
  case "$f" in sql/data/*|sql/fixes/*|sql/oneoff/*) continue;; esac
  [ -e "$S/$f" ] && continue
  c=$(newest "$f"); git cat-file -e "$c:$f" 2>/dev/null || continue
  copyfile $c "$f" "$f" "newest in repo (not recorded as installed by the Action)"
done
# Server scripts and Apps Script: newest version of each file across branches
for top in powershell apps-script; do
  for f in $(git log --all --format= --name-only -- "$top" | sort -u); do
    c=$(newest "$f"); git cat-file -e "$c:$f" 2>/dev/null || continue
    d=server/$f; [ $top = apps-script ] && d=$f
    copyfile $c "$f" "$d" "newest in repo (server copy in C:\\GIDC is not recorded)"
  done
done
# Workflows as plain text only
V=$(git rev-parse origin/claude/project-thread-v22e24)
for f in $(git ls-tree --name-only $V .github/workflows/); do
  copyfile $V "$f" "docs/workflows-as-text/$(basename $f).txt" "workflow file from the live install branch, renamed so it cannot run"
done
copyfile fe3254da36257b5c82a7a1a457b9baeff1808d71 CONTEXT.md docs/CONTEXT.md "system notes"
cp "$H/SNAPSHOT-README.md" "$S/README.md"
# Non code files are left out of the snapshot
find "$S" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.pdf' -o -iname '*.mp4' -o -iname '*.gz' -o -iname '*.gif' -o -iname '*.webp' -o -iname '*.ico' -o -iname '*.xlsx' -o -iname '*.woff*' \) -delete
rm -rf "$S/server/powershell/access-write-plans"
