#!/bin/sh
# 探测项目里的构建/测试入口，输出可脚本化成 gmk 目标的候选命令。
# 用法：在项目根目录执行 bash scripts/probe.sh [目录]

set -u

ROOT="${1:-.}"
if ! cd "$ROOT"; then
    echo "probe: 无法进入目录 $ROOT" >&2
    exit 1
fi

echo "== 项目根目录: $(pwd)"

if command -v gmk >/dev/null 2>&1; then
    echo "== gmk: $(command -v gmk)"
else
    echo "== gmk: 未安装（go install github.com/extrame/gmake/cmd/gmk@latest）"
fi

if [ -f GMakefile ]; then
    echo "== 已有 GMakefile"
    gmk --list 2>/dev/null || echo "   （解析失败，检查语法）"
fi
echo

# ---------- Node ----------
if [ -f package.json ]; then
    PM="npm"
    [ -f pnpm-lock.yaml ] && PM="pnpm"
    [ -f yarn.lock ] && PM="yarn"
    [ -f bun.lockb ] && PM="bun"
    echo "-- Node (package.json)，包管理器: $PM"
    sed -n '/"scripts"[[:space:]]*:[[:space:]]*{/,/}/p' package.json \
        | sed -n 's/^[[:space:]]*"\([^"]*\)"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/  '"$PM"' run \1   # \2/p'
    echo
fi

# ---------- Go ----------
if [ -f go.mod ]; then
    echo "-- Go (go.mod)"
    echo "  go mod download"
    echo "  go build ./..."
    echo "  go test ./..."
    echo "  go vet ./..."
    echo "  gofmt -l ."
    echo
fi

# ---------- Python ----------
if [ -f pyproject.toml ] || [ -f requirements.txt ] || [ -f Pipfile ] || [ -f setup.py ]; then
    echo "-- Python"
    echo "  python -m pytest"
    echo "  ruff check ."
    echo "  python -m build"
    echo
fi

# ---------- Rust ----------
if [ -f Cargo.toml ]; then
    echo "-- Rust"
    echo "  cargo build"
    echo "  cargo test"
    echo "  cargo clippy"
    echo
fi

# ---------- Java / Kotlin ----------
if [ -f pom.xml ]; then
    echo "-- Maven (pom.xml)"
    echo "  mvn -q package"
    echo "  mvn test"
    echo
elif [ -f build.gradle ] || [ -f build.gradle.kts ]; then
    echo "-- Gradle"
    echo "  gradle build"
    echo "  gradle test"
    echo
fi

# ---------- .NET ----------
if ls ./*.csproj >/dev/null 2>&1; then
    echo "-- .NET"
    echo "  dotnet build"
    echo "  dotnet test"
    echo
fi

# ---------- PHP ----------
if [ -f composer.json ]; then
    echo "-- PHP"
    echo "  composer install"
    echo "  composer test"
    echo
fi

# ---------- Docker ----------
if ls docker-compose*.yml compose*.yml >/dev/null 2>&1; then
    echo "-- Docker Compose"
    echo "  docker compose up -d"
    echo "  docker compose down"
    echo
fi

# ---------- 已有 Makefile ----------
if [ -f Makefile ]; then
    echo "-- 已有 Makefile（可参考的目标）"
    grep -nE '^[a-zA-Z0-9_.-]+:[^=]' Makefile | head -20
    echo
fi

# ---------- CI ----------
if [ -d .github/workflows ]; then
    echo "-- CI (.github/workflows)"
    for f in .github/workflows/*.yml .github/workflows/*.yaml; do
        [ -f "$f" ] || continue
        echo "  $f"
        grep -nE '^\s+(run|name):' "$f" | head -10 | sed 's/^/    /'
    done
    echo
fi

cat <<'EOF'
== 建议的目标名（与用户确认后再写进 GMakefile）
  install   装依赖
  fmt       格式化
  lint      静态检查
  test      单元测试（快速版用 test.fast）
  build     构建产物（环境变体用 build.prod）
  run       启动（参数用 $@ / $1 引用）
  deploy    发布（有副作用）
  clean     清理（有副作用，命令前加 -）
  status    状态/版本
EOF
