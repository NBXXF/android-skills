#!/usr/bin/env bash
#
# macro-design-check.sh — 宏观设计文本门禁
#
# 只查"能被文本识别的结构症状"。语义一致性、抽象阈值、变化性判断无法靠脚本，
# 必须靠 conformance 用例与 review，见 references/enforcement.md。
#
# 用法：
#   bash macro-design-check.sh [--root <项目根>] [--config <配置文件>]
#                              [--allow <豁免文件>] [--strict] [--only MD002] [--verbose]
#                              [--changed-only] [--base <git ref>]
#                              [--baseline <基线文件>] [--write-baseline] [--ratchet]
#   bash macro-design-check.sh --list-rules
#
# 退出码：0 = 通过；1 = 有 error（--strict 下含 warning）或 --ratchet 拒绝写入；
#         2 = 参数或配置错误
#
# 兼容 macOS 自带的 bash 3.2：不用关联数组、mapfile，空数组不直接展开。
#
set -uo pipefail

VERSION="1.3.0"

ROOT="."
ROOT_GIVEN=0
CONF=""
ALLOW_FILE=""
ALLOW_EXPLICIT=0
STRICT=0
VERBOSE=0
ONLY=""
CHANGED_ONLY=0
BASE="HEAD"
BASELINE_FILE=""
BASELINE_EXPLICIT=0
WRITE_BASELINE=0
RATCHET=0

KNOWN_RULES=" MD001 MD002 MD003 MD004 MD005 MD006 MD007 MD008 MD010 "

# 聚合型规则：判断的是"仓库里有没有"，不能只扫变更文件
REPO_SCOPE_RULES="MD008"

# 契约模块后缀（空格分隔；模块名含 contract 也算）：-api 对应发布库分层，
# -provider 对应工程内模块的契约层。实现模块路径关键词；实现类型名前缀（调用方 is/as 它即变体感知）。
CONTRACT_SUFFIX="-api -provider"
IMPL_HINTS="media3 bili ijk impl optional"
ENGINE_NAMES="Media3 Bili Ijk"

# 源码层关键词（不属于实现模块，但也不该感知变体）
DI_DIR="/di/"

usage() {
  cat <<'EOF'
macro-design-check.sh — 宏观设计文本门禁

  --root <dir>      扫描根目录，默认当前目录；可指向子目录
  --config <file>   配置文件（KEY=VALUE，见 references/enforcement.md）
  --allow <file>    豁免清单；默认 <root>/.macro-design-allow.txt
  --strict          warning 也返回非零
  --only <RULE>     只跑某条规则，如 --only MD002
  --changed-only    只扫 git 变更文件（含未跟踪），用于 pre-commit
  --base <git ref>  配合 --changed-only，比较基准，默认 HEAD
  --baseline <file> 存量基线文件，默认 <root>/.macro-design-baseline.txt
  --write-baseline  把当前违规写成基线（只在首次接入/收缩时用，须全量扫描）
  --ratchet         写基线时禁止增长：有新增或增加即拒绝写入并返回 1
  --list-rules      打印规则表
  --verbose         打印被豁免/被基线抑制的命中与扫描清单
  -h, --help        帮助

退出码：0 通过；1 有 error（--strict 下含 warning）或 --ratchet 拒绝写入；2 参数/配置错误。
只扫 Kotlin（*.kt），自动跳过 build/、.gradle/、.git/、node_modules/、.idea/。
聚合型规则（MD008）不受 --changed-only 影响，始终扫全量。
EOF
}

list_rules() {
  cat <<'EOF'
规则表（severity: error 阻断 / warn 提示）

MD001  warn   平行实现：NewXxx / XxxManager2 / XxxHelper2 / XxxImpl2 / XxxAdapter2 / XxxUtil2
MD002  error  变体分支扩散：BuildConfig.FLAVOR / when(engine) / is Media3Xxx
               （实现模块内部、/di/ 目录与测试源集豁免；Selector 必须放在 di/ 下）
MD003  error  契约泄漏：契约模块（*-api / *-provider / *contract*）里出现
               ExoPlayer / androidx.media3 / okhttp3 / bilibili / fun raw()
MD004  error  反射跳转：Class.forName / setClassName / findFragmentByTag(...)
MD005  warn   疑似静默降级：di/、Selector、Provider、Factory、Registry 里出现 return null
MD006  error  deprecated TODO 缺少 removeAfter 到期条件
MD007  warn   跨层 JSON：service/、repository/、data/ 包里直接使用 JSONObject/JSONArray/org.json
MD008  warn   契约缺一致性用例：同一能力 >= 2 个实现模块时，无 abstract *ContractTest 基类，
               或某实现未继承它 / 无测试源集
MD010  warn   函数参数出现 3 个以上 Boolean（boolean 爆炸 / 应用 sealed config）

注意：MD008 是聚合规则，--changed-only 下仍扫全量。
      行首为注释（//、*、/*）的行不参与匹配；字符串字面量里的关键字仍会命中。
存量收敛：--write-baseline 生成快照，--ratchet 只允许收缩；基线只抑制已知命中，新增照报。
EOF
}

missing_value() {
  echo "error: option '$1' requires a value" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --root)    [ $# -ge 2 ] || missing_value "$1"; ROOT="$2"; ROOT_GIVEN=1; shift 2 ;;
    --config)  [ $# -ge 2 ] || missing_value "$1"; CONF="$2"; shift 2 ;;
    --allow)   [ $# -ge 2 ] || missing_value "$1"; ALLOW_FILE="$2"; ALLOW_EXPLICIT=1; shift 2 ;;
    --strict)  STRICT=1; shift ;;
    --only)    [ $# -ge 2 ] || missing_value "$1"; ONLY="$2"; shift 2 ;;
    --changed-only) CHANGED_ONLY=1; shift ;;
    --base)    [ $# -ge 2 ] || missing_value "$1"; BASE="$2"; shift 2 ;;
    --baseline) [ $# -ge 2 ] || missing_value "$1"; BASELINE_FILE="$2"; BASELINE_EXPLICIT=1; shift 2 ;;
    --write-baseline) WRITE_BASELINE=1; shift ;;
    --ratchet) RATCHET=1; WRITE_BASELINE=1; shift ;;
    --verbose) VERBOSE=1; shift ;;
    --list-rules) list_rules; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

unknown_rule() {
  echo "error: unknown rule '$ONLY'（可选：${KNOWN_RULES# }）" >&2
  exit 2
}
if [ -n "$ONLY" ]; then
  # 先限定字符集，避免 glob 字符混进下面的匹配
  case "$ONLY" in MD[0-9][0-9][0-9]) ;; *) unknown_rule ;; esac
  case "$KNOWN_RULES" in *" $ONLY "*) ;; *) unknown_rule ;; esac
fi

# 临时文件统一清理
RAW_HITS=""
CHANGED_TMP=""
AGG_TMP=""
cleanup() {
  [ -n "$RAW_HITS" ] && rm -f "$RAW_HITS"
  [ -n "$CHANGED_TMP" ] && rm -f "$CHANGED_TMP"
  [ -n "$AGG_TMP" ] && rm -f "$AGG_TMP"
  return 0
}
on_signal() { cleanup; exit 130; }
trap cleanup EXIT
trap on_signal INT TERM

# ---------- 配置 ----------
abs_from_root() {
  case "$1" in
    /*) printf '%s' "$1" ;;
    *) printf '%s/%s' "$ROOT" "$1" ;;
  esac
}

CONF_ROOT=""
CONF_ALLOW=""
CONF_BASELINE=""
if [ -n "$CONF" ]; then
  [ -f "$CONF" ] || { echo "error: config not found: $CONF" >&2; exit 2; }
  n=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in
      *=*) ;;
      *) echo "error: ${CONF}:${n} 须为 KEY=VALUE 格式" >&2; exit 2 ;;
    esac
    key="$(printf '%s' "${line%%=*}" | tr -d '[:space:]')"
    # 值允许行内注释（# 前须有空白）与成对双引号；值内部不要写 " #"
    val="$(printf '%s' "${line#*=}" | sed \
      -e 's/[[:space:]]#.*$//' \
      -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
      -e 's/^"\(.*\)"$/\1/')"
    case "$key" in
      CONTRACT_SUFFIX) CONTRACT_SUFFIX="$val" ;;
      IMPL_HINTS)      IMPL_HINTS="$val" ;;
      ENGINE_NAMES)    ENGINE_NAMES="$val" ;;
      ALLOW_FILE)      CONF_ALLOW="$val" ;;
      BASELINE_FILE)   CONF_BASELINE="$val" ;;
      ROOT)            CONF_ROOT="$val" ;;
      *) echo "warning: 未知配置项 '${key}'，已忽略" >&2 ;;
    esac
  done < "$CONF"

  # 命令行显式给出的优先级高于配置文件
  if [ "$ROOT_GIVEN" -eq 0 ] && [ -n "$CONF_ROOT" ]; then ROOT="$CONF_ROOT"; fi
  if [ -n "$CONF_ALLOW" ] && [ "$ALLOW_EXPLICIT" -eq 0 ]; then
    # 配置里的相对路径以 --root 为基准，而不是当前工作目录
    ALLOW_FILE="$(abs_from_root "$CONF_ALLOW")"; ALLOW_EXPLICIT=1
  fi
  if [ -n "$CONF_BASELINE" ] && [ "$BASELINE_EXPLICIT" -eq 0 ]; then
    BASELINE_FILE="$(abs_from_root "$CONF_BASELINE")"; BASELINE_EXPLICIT=1
  fi
fi

# 去掉尾部斜杠：否则 "${file#$ROOT/}" 剥不掉前缀，豁免 glob 与基线 key 会全部失配
while [ "${#ROOT}" -gt 1 ]; do
  [ "${ROOT%/}" = "$ROOT" ] && break
  ROOT="${ROOT%/}"
done
[ -d "$ROOT" ] || { echo "error: root not found: $ROOT" >&2; exit 2; }

# 引擎名会拼进正则，只允许字母数字下划线
if ! printf '%s' "$ENGINE_NAMES" | grep -qE '^[A-Za-z0-9_[:space:]]+$'; then
  echo "error: ENGINE_NAMES 只能包含字母、数字、下划线与空格：$ENGINE_NAMES" >&2
  exit 2
fi
ENGINE_RE="$(printf '%s' "$ENGINE_NAMES" | xargs 2>/dev/null | tr ' ' '|')"
[ -n "$CONTRACT_SUFFIX" ] && [ -n "$IMPL_HINTS" ] && [ -n "$ENGINE_RE" ] || {
  echo "error: CONTRACT_SUFFIX / IMPL_HINTS / ENGINE_NAMES 不能为空" >&2
  exit 2
}

[ -n "$ALLOW_FILE" ] || ALLOW_FILE="$ROOT/.macro-design-allow.txt"
[ -n "$BASELINE_FILE" ] || BASELINE_FILE="$ROOT/.macro-design-baseline.txt"
# 显式指定的豁免文件必须存在：路径写错会让豁免静默失效，等同于悄悄放宽门禁
if [ "$ALLOW_EXPLICIT" -eq 1 ] && [ ! -f "$ALLOW_FILE" ]; then
  echo "error: allow file not found: $ALLOW_FILE" >&2
  exit 2
fi
if [ "$BASELINE_EXPLICIT" -eq 1 ] && [ "$WRITE_BASELINE" -eq 0 ] && [ ! -f "$BASELINE_FILE" ]; then
  echo "note: 基线文件不存在：${BASELINE_FILE}（首次接入请用 --write-baseline 生成）" >&2
fi

# 写基线必须基于全量扫描，否则没扫到的文件会从基线里消失，下次全量跑全部变成"新增"
if [ "$WRITE_BASELINE" -eq 1 ]; then
  if [ -n "$ONLY" ]; then
    echo "error: --write-baseline 不能与 --only 同用（会抹掉其他规则的基线）" >&2
    exit 2
  fi
  if [ "$CHANGED_ONLY" -eq 1 ]; then
    echo "error: --write-baseline 不能与 --changed-only 同用（未变更文件的基线会被抹掉）" >&2
    exit 2
  fi
fi

ALLOW_RULE=()
ALLOW_GLOB=()
if [ -f "$ALLOW_FILE" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    ALLOW_RULE[${#ALLOW_RULE[@]}]="$(printf '%s' "$line" | awk '{print $1}')"
    ALLOW_GLOB[${#ALLOW_GLOB[@]}]="$(printf '%s' "$line" | awk '{print $2}')"
  done < "$ALLOW_FILE"
fi

# ---------- 基线（存量违规快照） ----------
# 与豁免的区别：豁免是"人批准的、要写理由的永久例外"；基线是"机器快照、只减不增"。
# 基线只抑制**已知**命中，新增命中一律照报，所以它能收敛存量而不掩盖新债。
BL_KEY=()
BL_CNT=()
BL_SEEN=()
KNOWN_COUNT=0
GONE_COUNT=0

bl_key() { printf '%s\t%s' "$1" "$2"; }

bl_find() {
  local key i=0 n=${#BL_KEY[@]}
  key="$(bl_key "$1" "$2")"
  BL_IDX=-1
  while [ "$i" -lt "$n" ]; do
    if [ "${BL_KEY[$i]}" = "$key" ]; then BL_IDX=$i; return 0; fi
    i=$((i + 1))
  done
  return 1
}

load_baseline() {
  [ -f "$BASELINE_FILE" ] || return 0
  local r p c
  while IFS=$'\t' read -r r p c || [ -n "$r" ]; do
    case "$r" in ''|'#'*) continue ;; esac
    [ -n "$p" ] || continue
    case "$c" in ''|*[!0-9]*) c=1 ;; esac
    BL_KEY[${#BL_KEY[@]}]="$(bl_key "$r" "$p")"
    BL_CNT[${#BL_CNT[@]}]="$c"
    BL_SEEN[${#BL_SEEN[@]}]=0
  done < "$BASELINE_FILE"
}

# 命中基线且未超额 → 抑制；超额部分照常上报（不许用旧条数掩盖新增）
bl_suppress() {
  local rule="$1" rel="$2"
  # 写基线时不做抑制，否则写出来的还是"旧基线"
  [ "$WRITE_BASELINE" -eq 1 ] && return 1
  bl_find "$rule" "$rel" || return 1
  if [ "${BL_SEEN[$BL_IDX]}" -lt "${BL_CNT[$BL_IDX]}" ]; then
    BL_SEEN[$BL_IDX]=$(( ${BL_SEEN[$BL_IDX]} + 1 ))
    return 0
  fi
  return 1
}

load_baseline

# 原始命中流水，供 --write-baseline 聚合（豁免的不进基线，另行管理）
RAW_HITS="$(mktemp "${TMPDIR:-/tmp}/macro-design-hits.XXXXXX")" || {
  echo "error: 无法创建临时文件" >&2; exit 2; }

# ---------- 文件集 ----------
# ALL_FILES：全量，供聚合规则使用；FILES：本次实际扫描的文件
ALL_FILES=()
while IFS= read -r f; do
  [ -n "$f" ] && ALL_FILES[${#ALL_FILES[@]}]="$f"
done < <(find "$ROOT" \
  \( -name build -o -name .gradle -o -name .git -o -name node_modules -o -name .idea \) -prune -o \
  -name '*.kt' -print 2>/dev/null)

if [ ${#ALL_FILES[@]} -eq 0 ]; then
  echo "macro-design-check: 未发现 Kotlin 源码（root=${ROOT}），跳过。"
  exit 0
fi

FILES=("${ALL_FILES[@]}")

# ---------- 增量模式 ----------
# --changed-only：只扫 git 变更文件（已暂存 + 未暂存 + 未跟踪）。
# 逐文件规则安全；聚合规则（MD008）仍用 ALL_FILES，否则永远判不出"仓库缺用例"。
if [ "$CHANGED_ONLY" -eq 1 ]; then
  if ! command -v git >/dev/null 2>&1 || ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    echo "macro-design-check: 非 git 仓库或缺少 git，--changed-only 退化为全量扫描。" >&2
    CHANGED_ONLY=0
  else
    CHANGED_TMP="$(mktemp "${TMPDIR:-/tmp}/macro-design-changed.XXXXXX")" || {
      echo "error: 无法创建临时文件" >&2; exit 2; }

    # --relative：路径相对 --root 输出。缺了它，--root 指向子目录时会拼出错误路径、一个文件都扫不到。
    # core.quotepath=false：非 ASCII 文件名不要转义加引号，否则按路径找不到文件、被静默跳过。
    if git -C "$ROOT" rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null 2>&1; then
      git -C "$ROOT" -c core.quotepath=false diff --name-only --relative \
        --diff-filter=ACMR "$BASE" -- . > "$CHANGED_TMP" 2>/dev/null
    else
      # 基准不存在（拼写错误，或首次提交前没有历史）：已跟踪文件全部视为变更，宁多扫不漏扫
      echo "note: base '${BASE}' 不存在或尚无提交，已跟踪文件按全量处理。" >&2
      git -C "$ROOT" -c core.quotepath=false ls-files -- . > "$CHANGED_TMP" 2>/dev/null
    fi
    git -C "$ROOT" -c core.quotepath=false ls-files --others --exclude-standard -- . >> "$CHANGED_TMP" 2>/dev/null

    FILES=()
    while IFS= read -r rel; do
      [ -n "$rel" ] || continue
      case "$rel" in *.kt) ;; *) continue ;; esac
      if [ "$ROOT" = "." ]; then
        p="./$rel"
      else
        p="$ROOT/$rel"
      fi
      [ -f "$p" ] || continue          # 删除的文件不参与扫描
      FILES[${#FILES[@]}]="$p"
    done < <(LC_ALL=C sort -u "$CHANGED_TMP")

    if [ ${#FILES[@]} -eq 0 ]; then
      # 不直接退出：MD008 这类聚合规则仍需全量跑，否则"缺用例"永远发现不了
      echo "macro-design-check: 本次改动无 .kt 文件（base=${BASE}），仅执行聚合规则。"
    fi
    [ "$VERBOSE" -eq 1 ] && printf 'note: 增量模式 base=%s，命中 %s 个 .kt\n' "$BASE" "${#FILES[@]}" >&2
  fi
fi

# ---------- 判定工具 ----------
module_of() {
  case "$1" in
    */src/*) printf '%s' "${1%%/src/*}" ;;
    *) printf '%s' "$(dirname "$1")" ;;
  esac
}
base_of() { local m; m="$(module_of "$1")"; printf '%s' "${m##*/}"; }

# 相对 --root 的路径：豁免 glob、基线 key、输出统一用它
rel_of() {
  case "$ROOT" in
    ".") printf '%s' "${1#./}" ;;
    "/") printf '%s' "${1#/}" ;;
    *)   printf '%s' "${1#"$ROOT"/}" ;;
  esac
}

is_test_path() {
  case "$1" in
    */src/test/*|*/src/androidTest/*|*/src/testFixtures/*|*/src/screenshotTest/*) return 0 ;;
  esac
  return 1
}
is_contract() {
  local b s; b="$(base_of "$1")"
  case "$b" in *contract*) return 0 ;; esac
  for s in $CONTRACT_SUFFIX; do
    case "$b" in *"$s") return 0 ;; esac
  done
  return 1
}
is_impl() {
  local b h; b="$(base_of "$1")"
  for h in $IMPL_HINTS; do
    case "$b" in *"$h"*) return 0 ;; esac
  done
  return 1
}
is_di() { case "$1" in *"$DI_DIR"*) return 0 ;; esac; return 1; }

# 能力名 = 模块目录名去掉实现关键词与分隔符：player-media3 / player-bili → player
capability_of() {
  local b h; b="$(base_of "$1")"
  for h in $IMPL_HINTS; do
    case "$b" in
      *"$h"*) b="${b//"$h"/}"; break ;;
    esac
  done
  printf '%s' "$b" | tr -d -- '-_ '
}

f_all() { return 0; }
f_contract() { is_contract "$1"; }
f_no_impl() { ! is_impl "$1"; }
# 变体判断只允许出现在实现模块内部与 di/ 目录（Selector 也放 di/ 下）；测试源集里断言具体实现类型是正常的
f_variant_scope() { ! is_impl "$1" && ! is_di "$1" && ! is_test_path "$1"; }
f_not_test() { ! is_test_path "$1"; }
f_service_repo() { case "$1" in */service/*|*/repository/*|*/data/*) return 0 ;; esac; return 1; }
f_spi_ish() {
  case "$(basename "$1")" in
    *Selector*|*Provider*|*Factory*|*Spi*|*SPI*|*Registry*) return 0 ;;
  esac
  is_di "$1"
}

# ---------- 输出 ----------
ERR_COUNT=0
WARN_COUNT=0
SKIP_COUNT=0

allowed() {
  local rule="$1" file="$2" i=0 n=${#ALLOW_RULE[@]}
  file="$(rel_of "$file")"
  while [ "$i" -lt "$n" ]; do
    if [ "${ALLOW_RULE[$i]}" = "$rule" ]; then
      case "$file" in ${ALLOW_GLOB[$i]}) return 0 ;; esac
    fi
    i=$((i + 1))
  done
  return 1
}

report() {
  local rule="$1" sev="$2" file="$3" line="$4" msg="$5"
  local rel
  rel="$(rel_of "$file")"
  if allowed "$rule" "$file"; then
    SKIP_COUNT=$((SKIP_COUNT + 1))
    [ "$VERBOSE" -eq 1 ] && printf '  [skip %s] %s\n' "$rule" "$rel"
    return 0
  fi
  # 豁免优先，豁免掉的不进基线（两套机制各管一段，不重叠）
  printf '%s\t%s\n' "$rule" "$rel" >> "$RAW_HITS"
  if bl_suppress "$rule" "$rel"; then
    KNOWN_COUNT=$((KNOWN_COUNT + 1))
    [ "$VERBOSE" -eq 1 ] && printf '  [baseline %s] %s:%s\n' "$rule" "$rel" "$line"
    return 0
  fi
  # 模块级命中没有行号，不要把 "-" 拼成 path:-
  if [ "$line" = "-" ]; then
    printf '[%s][%s] %s\n    %s\n' "$rule" "$sev" "$rel" "$msg"
  else
    printf '[%s][%s] %s:%s\n    %s\n' "$rule" "$sev" "$rel" "$line" "$msg"
  fi
  if [ "$sev" = "error" ]; then ERR_COUNT=$((ERR_COUNT + 1)); else WARN_COUNT=$((WARN_COUNT + 1)); fi
}

selected() {
  [ -z "$ONLY" ] && return 0
  [ "$1" = "$ONLY" ]
}

scan() {
  local rule="$1" sev="$2" pattern="$3" filter="$4" msg="$5"
  selected "$rule" || return 0
  local f hit
  for f in ${FILES[@]+"${FILES[@]}"}; do
    "$filter" "$f" || continue
    # 行首为注释的行不参与匹配；字符串字面量里的关键字仍会命中（脚本不解析语法）
    while IFS= read -r hit; do
      [ -z "$hit" ] && continue
      report "$rule" "$sev" "$f" "${hit%%:*}" "$msg → $(printf '%s' "${hit#*:}" | cut -c1-100)"
    done < <(grep -nE "$pattern" "$f" 2>/dev/null | grep -vE '^[0-9]+:[[:space:]]*(//|/\*|\*)')
  done
}

# ---------- MD001 平行实现 ----------
scan MD001 warn \
  '^[[:space:]]*(open |abstract |internal |private |data |sealed )*(class|object|interface)[[:space:]]+(New[A-Z][A-Za-z0-9_]*|[A-Za-z0-9_]*(Manager2|Helper2|Impl2|Adapter2|Util2|Utils2))' \
  f_not_test \
  "疑似平行第二套实现；先合契约，不要新增第二入口"

# ---------- MD002 变体分支扩散 ----------
scan MD002 error \
  "BuildConfig\\.FLAVOR|when[[:space:]]*\\([^)]*[Ee]ngine|(is|as)[[:space:]]+(${ENGINE_RE})[A-Za-z0-9_]*" \
  f_variant_scope \
  "变体判断只能出现在 di/ 目录（DI 绑定、Selector、路由注册）或实现模块内部；业务层改读 capability"

# ---------- MD003 契约泄漏 ----------
scan MD003 error \
  'ExoPlayer|ijkmedia|IjkMediaPlayer|okhttp3\.|androidx\.media3|[Bb]ili[A-Z]|fun[[:space:]]+raw[[:space:]]*\(' \
  f_contract \
  "契约模块不得出现实现/三方类型，也不得提供 raw() 逃生口"

# ---------- MD004 反射跳转 ----------
scan MD004 error \
  'Class\.forName|setClassName[[:space:]]*\(|findFragmentByTag[[:space:]]*\(' \
  f_not_test \
  "禁止反射/类名字符串跳转，改路由 URI 或 SPI 注册"

# ---------- MD005 疑似静默降级 ----------
scan MD005 warn \
  'return[[:space:]]+null|\?:[[:space:]]*return([[:space:]]*$|[[:space:]]+null)' \
  f_spi_ish \
  "SPI/选择点返回 null 视为静默降级；必需能力立即失败，可选能力改 no-op / 降级链 / 明确错误"

# ---------- MD006 deprecated 无到期 ----------
if selected MD006; then
  for f in ${FILES[@]+"${FILES[@]}"}; do
    is_test_path "$f" && continue
    while IFS= read -r hit; do
      [ -z "$hit" ] && continue
      case "$hit" in
        *removeAfter*) ;;
        *) report MD006 error "$f" "${hit%%:*}" "deprecated TODO 缺少 removeAfter，会有永久并存风险" ;;
      esac
    done < <(grep -nE 'TODO\(deprecated' "$f" 2>/dev/null)
  done
fi

# ---------- MD007 跨层 JSON ----------
scan MD007 warn \
  'JSONObject|JSONArray|org\.json\.' \
  f_service_repo \
  "跨层数据必须用模型对象，JSON 解析只交给网络边界（converter / interceptor）"

# ---------- MD008 契约缺一致性用例 ----------
# 聚合规则，始终用 ALL_FILES：增量模式下也必须能判断"仓库里有没有用例"。
# 只有"同一能力出现 >= 2 个实现模块"才算多实现：实现模块按去掉实现关键词后的能力名分组。
# 单实现模块（如 xxx-impl）不要求 conformance 用例，与抽象阈值一致；
# 两套实现命名对不上时可能漏报，这一部分靠 review 兜底。
if selected MD008; then
  has_contract=0
  contract_at=""
  test_bases=" "
  CAP_KEY=()
  CAP_MODS=()
  for f in "${ALL_FILES[@]}"; do
    if is_contract "$f"; then
      has_contract=1
      [ -z "$contract_at" ] && contract_at="$(module_of "$f")"
    fi
    if is_impl "$f" && ! is_test_path "$f"; then
      m="$(module_of "$f")"
      k="$(capability_of "$m")"
      found=-1
      i=0
      while [ "$i" -lt "${#CAP_KEY[@]}" ]; do
        [ "${CAP_KEY[$i]}" = "$k" ] && { found=$i; break; }
        i=$((i + 1))
      done
      if [ "$found" -eq -1 ]; then
        CAP_KEY[${#CAP_KEY[@]}]="$k"
        CAP_MODS[${#CAP_MODS[@]}]="$m"
      elif ! printf '%s\n' "${CAP_MODS[$found]}" | grep -Fxq -- "$m"; then
        CAP_MODS[$found]="${CAP_MODS[$found]}"$'\n'"$m"
      fi
    fi
    case "$f" in
      *ContractTest*.kt|*contractTest*.kt|*Conformance*.kt|*conformance*.kt)
        # 只认抽象类：抽象类才是能被多实现继承的用例骨架
        if grep -qE '^[[:space:]]*(abstract|internal[[:space:]]+abstract)[[:space:]]+(class|fun)' "$f" 2>/dev/null; then
          b="$(basename "$f" .kt)"
          case "$test_bases" in
            *" $b "*) ;;
            *) test_bases="$test_bases$b " ;;
          esac
        fi
        ;;
    esac
  done

  # 只保留出现 >= 2 个实现模块的能力
  variant_mods=""
  variant_count=0
  i=0
  while [ "$i" -lt "${#CAP_KEY[@]}" ]; do
    mods="${CAP_MODS[$i]}"
    n="$(printf '%s\n' "$mods" | grep -c .)"
    if [ "$n" -ge 2 ]; then
      variant_count=$((variant_count + n))
      variant_mods="${variant_mods}${mods}"$'\n'
    fi
    i=$((i + 1))
  done

  if [ "$has_contract" -eq 1 ] && [ "$variant_count" -ge 2 ]; then
    bases_disp="$(printf '%s' "$test_bases" | sed 's/^ *//; s/ *$//; s/  */, /g')"
    if [ "$test_bases" = " " ]; then
      report MD008 warn "${contract_at:-$ROOT}/" "-" \
        "有 ${variant_count} 个实现模块属于同一能力的多套实现，但未发现 abstract *ContractTest 基类；多实现一致性没有执行力"
    else
      while IFS= read -r m; do
        [ -n "$m" ] || continue
        test_dirs=()
        for d in "$m"/src/*/; do
          [ -d "$d" ] || continue
          # test / androidTest / testFixtures / flavor 专属源集（testMedia3）等都算测试源集
          case "$(basename "$d")" in
            *[tT]est*) test_dirs[${#test_dirs[@]}]="${d%/}" ;;
          esac
        done
        if [ "${#test_dirs[@]}" -eq 0 ]; then
          report MD008 warn "$m/" "-" "实现模块无测试源集，不可能跑一致性用例（基类：${bases_disp}）"
          continue
        fi
        found=0
        for b in $test_bases; do
          # 注意：不能加 -q，-q 会把 -l 的文件名一并吞掉，导致永远判成"未继承"
          if grep -rl "$b" ${test_dirs[@]+"${test_dirs[@]}"} 2>/dev/null | head -1 | grep -q .; then
            found=1
            break
          fi
        done
        [ "$found" -eq 0 ] && report MD008 warn "$m/" "-" \
          "实现未继承一致性用例基类（${bases_disp}）；该实现等于没被验证"
      done <<<"$variant_mods"
    fi
  fi
fi

# ---------- MD010 boolean 爆炸 ----------
if selected MD010; then
  for f in ${FILES[@]+"${FILES[@]}"}; do
    is_test_path "$f" && continue
    while IFS= read -r hit; do
      [ -z "$hit" ] && continue
      report MD010 warn "$f" "${hit%%:*}" "参数出现 3 个以上 Boolean，改 sealed config 或槽位 → ${hit#*:}"
    done < <(awk '
      function cnt(s, re,   t) { t = s; return gsub(re, "&", t) }
      # 注释行不参与匹配；只看 fun 的参数表，主构造函数不查（数据模型带多个 Boolean 标志是正常的）
      /^[ \t]*\/\// { next }
      collecting == 0 && $0 ~ /(^|[ \t])fun[ \t]/ { collecting = 1; buf = ""; start = NR }
      collecting == 1 {
        buf = buf " " $0
        if (cnt(buf, "\\(") > 0 && cnt(buf, "\\(") <= cnt(buf, "\\)")) {
          if (cnt(buf, ":[ ]*Boolean") >= 3) {
            msg = buf
            sub(/^[ \t]+/, "", msg)
            printf "%d:%s\n", start, substr(msg, 1, 90)
          }
          collecting = 0; buf = ""
        }
      }
    ' "$f" 2>/dev/null)
  done
fi

# ---------- 基线写回 ----------
if [ "$WRITE_BASELINE" -eq 1 ]; then
  AGG_TMP="$(mktemp "${TMPDIR:-/tmp}/macro-design-agg.XXXXXX")" || {
    echo "error: 无法创建临时文件" >&2; exit 2; }
  awk -F'\t' 'NF>=2 { c[$1 "\t" $2]++ } END { for (k in c) printf "%s\t%d\n", k, c[k] }' "$RAW_HITS" \
    | LC_ALL=C sort > "$AGG_TMP"

  # 条目数与命中数分开统计：收缩提示比较的是命中数，不能拿行数去比条数
  old_entries="${#BL_KEY[@]}"
  old_total=0
  i=0
  while [ "$i" -lt "$old_entries" ]; do
    old_total=$((old_total + ${BL_CNT[$i]})); i=$((i + 1))
  done
  new_entries="$(awk 'END { print NR + 0 }' "$AGG_TMP")"
  new_total="$(awk -F'\t' '{ s += $3 } END { print s + 0 }' "$AGG_TMP")"

  # --ratchet：只允许收缩。任何新增/增长都拒绝写入，防止"顺手把新债写进基线"。
  # 首次接入（基线不存在或为空）没有可比对象，直接放行。
  if [ "$RATCHET" -eq 1 ] && [ "$old_entries" -gt 0 ]; then
    increases=""
    while IFS=$'\t' read -r r p c; do
      [ -n "$r" ] || continue
      if bl_find "$r" "$p"; then
        [ "$c" -gt "${BL_CNT[$BL_IDX]}" ] && increases="${increases}[$r] $p  ${BL_CNT[$BL_IDX]} -> ${c}"$'\n'
      else
        increases="${increases}[$r] $p  新增 ${c}"$'\n'
      fi
    done < "$AGG_TMP"
    if [ -n "$increases" ]; then
      rm -f "$AGG_TMP"
      echo
      echo "基线拒绝写入：以下条目在增长（--ratchet 只允许收缩）"
      printf '%s' "$increases" | sed 's/^/    /'
      echo "如果确实要接收这批新增，去掉 --ratchet 重跑，并让 review 知道。"
      exit 1
    fi
  fi

  {
    echo "# macro-design-baseline — 存量违规快照（只减不增）"
    echo "# 生成: bash scripts/macro-design-check.sh --root . --write-baseline --ratchet"
    echo "# 格式: RULE<TAB>相对路径<TAB>条数；不要手工编辑，用脚本重算"
    cat "$AGG_TMP"
  } > "${BASELINE_FILE}.tmp.$$" && mv "${BASELINE_FILE}.tmp.$$" "$BASELINE_FILE"
  rm -f "$AGG_TMP"

  echo
  echo "已写入基线：${BASELINE_FILE}"
  echo "  条目 ${new_entries} 条（上一版 ${old_entries} 条），命中 ${new_total} 条（上一版 ${old_total} 条）"
  if [ "$old_total" -gt 0 ] && [ "$new_total" -lt "$old_total" ]; then
    echo "  收缩 $((old_total - new_total)) 条命中，已锁定。"
  elif [ "$old_total" -gt 0 ] && [ "$new_total" -gt "$old_total" ]; then
    echo "  注意：基线比上一版多 $((new_total - old_total)) 条命中，说明新增了存量债（未加 --ratchet）。"
  fi
  exit 0
fi

# ---------- 基线衰减（已消除的存量） ----------
# 增量/单规则模式下没扫到的文件不能算"已消除"，否则会误导收缩
if [ -z "$ONLY" ] && [ "$CHANGED_ONLY" -eq 0 ]; then
  i=0
  while [ "$i" -lt "${#BL_CNT[@]}" ]; do
    if [ "${BL_SEEN[$i]}" -lt "${BL_CNT[$i]}" ]; then
      GONE_COUNT=$((GONE_COUNT + ${BL_CNT[$i]} - ${BL_SEEN[$i]}))
    fi
    i=$((i + 1))
  done
fi

# ---------- 汇总 ----------
echo
if [ "$CHANGED_ONLY" -eq 1 ]; then
  # 变量必须用 ${} 包住：紧跟中文时 bash 会把全角字符并进变量名
  echo "macro-design-check v$VERSION: 增量扫描 ${#FILES[@]}/${#ALL_FILES[@]} 个 .kt（base=${BASE}，MD008 仍全量），error ${ERR_COUNT}，warn ${WARN_COUNT}，豁免 ${SKIP_COUNT}，基线抑制 ${KNOWN_COUNT}"
else
  echo "macro-design-check v$VERSION: 扫描 ${#ALL_FILES[@]} 个 .kt 文件，error ${ERR_COUNT}，warn ${WARN_COUNT}，豁免 ${SKIP_COUNT}，基线抑制 ${KNOWN_COUNT}"
fi
if [ "$GONE_COUNT" -gt 0 ]; then
  echo "基线中 ${GONE_COUNT} 条已消除：跑 --write-baseline --ratchet 收缩，别让旧条数给未来留口子。"
fi
if [ "$ERR_COUNT" -gt 0 ]; then
  echo "存在结构性 error：先修结构，不要继续加功能（见 references/anti-patterns.md §14 返工顺序）。"
  exit 1
fi
if [ "$STRICT" -eq 1 ] && [ "$WARN_COUNT" -gt 0 ]; then
  echo "--strict：warning 也视为失败。"
  exit 1
fi
echo "通过。"
exit 0
