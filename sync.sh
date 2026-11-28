#!/usr/bin/env bash
# sync.sh — 把本仓库的 5 个 skill 同步到一个或多个安装目录
#
# 用法：
#   ./sync.sh                       同步到 ~/.workbuddy/skills（默认）
#   ./sync.sh --dry-run             只看会改什么，不动文件
#   ./sync.sh --to DIR              同步到指定目录
#   ./sync.sh --to DIR --to DIR2    同步到多个目录（按顺序）
#
# 为什么要多目标：有的环境会优先扫描项目级 .workbuddy/skills，
#   用户级那份被同名遮蔽。只装用户级时，会静默读到旧版且没有任何报错。
#   这类环境的正确做法是把两处都同步一遍。
#
# 三种场景都适用：
#   1. 刚 clone 下来，想装上         → 直接跑
#   2. 改完 skill，想同步到已装的    → 直接跑（旧版自动备份成 .bak_时间戳）
#   3. 只想看会改什么                → 加 --dry-run
#
# 只碰下面 SKILLS 里列出的 5 个，其余（比如你自己的 deja-history）一概不动。
#
# 注意：这 5 个必须一起装。recipe/swarm/verify-app/encode-lessons 互相独立，
#       但 deliver 依赖它们四个——只装 deliver 会在第一个重档任务里断掉。
# 装完要新开一个会话才生效——技能清单是会话启动时生成的。

set -uo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
SKILLS=(deliver recipe swarm verify-app encode-lessons)

DRY=0
TARGETS=""

usage() {
  sed -n '3,24p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY=1
      ;;
    --to)
      shift
      if [ -z "${1:-}" ]; then
        echo "✗ --to 需要一个目录参数"
        exit 2
      fi
      TARGETS="${TARGETS}${1}"$'\n'
      ;;
    --to=*)
      TARGETS="${TARGETS}${1#--to=}"$'\n'
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "✗ 未知参数: $1（用 --help 看用法）"
      exit 2
      ;;
  esac
  shift
done

if [ -z "$TARGETS" ]; then
  TARGETS="${HOME}/.workbuddy/skills"$'\n'
fi

# ---------- 前置检查：源必须完整 ----------
if [ ! -d "$SRC" ]; then
  echo "✗ 源目录不存在: $SRC"
  exit 1
fi

broken=0
for s in "${SKILLS[@]}"; do
  src_file="$SRC/$s/SKILL.md"
  if [ ! -f "$src_file" ]; then
    printf "✗ %-16s 源里没有 SKILL.md\n" "$s"
    broken=$((broken + 1))
    continue
  fi
  if ! head -20 "$src_file" | grep -q '^name:' || ! head -20 "$src_file" | grep -q '^description:'; then
    printf "✗ %-16s frontmatter 缺 name 或 description\n" "$s"
    broken=$((broken + 1))
  fi
done
if [ "$broken" -gt 0 ]; then
  echo "✗ 源不完整，先修好再同步"
  exit 1
fi

echo "源  : $SRC"
[ "$DRY" -eq 1 ] && echo "模式: dry-run（不改文件）"
echo

# ---------- 逐目标、逐条同步 ----------
changed=0
skipped=0
failed=0

while IFS= read -r DST; do
  [ -z "$DST" ] && continue

  echo "目标: $DST"
  if [ ! -d "$DST" ]; then
    echo "→ 目录不存在，将创建"
    if [ "$DRY" -eq 0 ]; then
      mkdir -p "$DST"
    fi
  fi

  for s in "${SKILLS[@]}"; do
    src_file="$SRC/$s/SKILL.md"
    dst_dir="$DST/$s"
    dst_file="$dst_dir/SKILL.md"

    # 不存在 → 新增
    if [ ! -f "$dst_file" ]; then
      printf "＋ %-16s 新增\n" "$s"
      if [ "$DRY" -eq 0 ]; then
        mkdir -p "$dst_dir"
        cp "$src_file" "$dst_file"
      fi
      changed=$((changed + 1))
      continue
    fi

    # 内容一致 → 跳过
    if cmp -s "$src_file" "$dst_file"; then
      printf "= %-16s 已是最新\n" "$s"
      skipped=$((skipped + 1))
      continue
    fi

    # 有差异 → 备份后覆盖
    printf "↑ %-16s 有更新" "$s"
    if [ "$DRY" -eq 0 ]; then
      cp "$dst_file" "$dst_file.bak_$(date +%Y%m%d_%H%M%S)"
      cp "$src_file" "$dst_file"
      if cmp -s "$src_file" "$dst_file"; then
        printf "（旧版已备份）"
      else
        printf "（写入校验失败）"
        failed=$((failed + 1))
      fi
    fi
    echo
    changed=$((changed + 1))
  done
  echo
done <<< "$TARGETS"

# ---------- 结果 ----------
echo "─────────────────────────────"
printf "改动 %d / 跳过 %d / 失败 %d\n" "$changed" "$skipped" "$failed"

if [ "$failed" -gt 0 ]; then
  echo "✗ 有失败项，先修好再同步"
  exit 1
fi
if [ "$DRY" -eq 1 ]; then
  echo "（dry-run，未写入）"
elif [ "$changed" -eq 0 ]; then
  echo "全部已是最新，无需同步"
else
  echo
  echo "✓ 已同步。**新开一个会话才生效**——技能清单在会话启动时生成。"
fi
