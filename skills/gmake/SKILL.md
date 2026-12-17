---
name: gmake
description: Write, review and run GMakefile scripts for gmake (command name gmk, CSS-like selector syntax), including handing build and test workflows to an AI agent. Use when creating or editing GMakefile, running targets, or setting gmake up for agent use. Do not use for general shell scripting.
---

# GMakefile 编写、运行与 agent 配置

gmk 读取项目里的 `GMakefile`，按类 CSS 选择器语法定义的指令执行命令。命令以参数数组直接
执行、**不经过 shell**——agent 传入的参数只会是参数，不会变成新命令。

本文三部分：语法速查 → 怎么写 → 怎么配给 agent。完整文档见仓库的 `README.zh-cn.md`，
配套脚本与模板在本 skill 目录下的 `scripts/`、`assets/`。

## 何时使用

- 需要新建或修改 `GMakefile`
- 需要把项目里反复敲的一串命令（构建、测试、发布、备份、日志、容器操作）脚本化成目标
- 需要运行、调试 gmk 指令
- 需要把构建、测试、发布交给 AI agent 执行

## 语法速查

指令（名称 + 可选类/ID/属性 + 命令块）：

```css
build.deploy#main[platform=linux] {
    go build -o app main.go
    -rm -rf dist
}
```

依赖（括号内写选择器，逗号或换行分隔）：

```css
all (build.deploy, fmt) {
    echo done
}
```

变量与条件（YAML 定义，`$名` 引用；`@名:updated` 表示变量变化才执行）：

```css
var.deploy {
    version: 1.0.0
}
app.deploy@version:updated (.deploy) {
    echo $version
}
```

环境变量（ID 形式或 YAML 形式，`.append` 表示追加）：

```css
env.deploy#GREET {
    hello
}
env.deploy {
    MODE: dev
}
env.deploy#PATH.append {
    /opt/local/bin
}
```

指令参数（第一个命令行参数是选择器，其余用 `$@` / `$1` 引用）：

```css
run {
    ./run.sh $@
}
```

```bash
./gmk run a b          # 相当于 ./run.sh a b
./gmk run --port 3000  # 以 - 开头的参数写在选择器之后
```

## 写 GMakefile

1. 在项目根目录创建 `GMakefile`（**文件名区分大小写**）。
2. 编写指令，每行一条命令，**行尾不要写分号**。
3. 运行验证：

```bash
gmk all            # 执行最后一条指令
gmk <selector>     # 执行匹配的指令
gmk --list         # 先看有哪些目标，不执行
gmk -verbose 5 all # 调试日志
```

若修改了 gmk 源码，先重新构建并安装：

```bash
go build -o gmk ./cmd/gmk
go install .
```

## 脚本化常见指令

gmk 适合把「每次都要手动敲的一串命令」固化成命名目标：一个项目一份 `GMakefile`，
`gmk <名字>` 即可复现，命令以参数向量执行，不依赖 shell。

```css
/* 开发日常 */
dev (install) {
    go run ./cmd/server
}

install {
    go mod download
}

check (fmt, vet, test) {
    echo checked
}

fmt {
    gofmt -w .
}

vet {
    go vet ./...
}

test {
    go test ./...
}

/* 用属性区分环境，避免复制多份目标 */
release[env=prod] {
    go build -o dist/app ./cmd/server
}

release[env=dev] {
    go build -race -o dist/app-dev ./cmd/server
}

/* 运维类命令同样可以脚本化 */
backup {
    pg_dump mydb -f $currentDir/backup.sql
}

logs {
    tail -n 200 $currentDir/logs/app.log
}

docker.up {
    docker compose up -d
}

docker.down {
    docker compose down
}
```

```bash
gmk dev                  # 先装依赖再启动
gmk check                # 依次执行 fmt、vet、test
gmk 'release[env=prod]'  # 选择器含 [ ] 时加引号
gmk docker.up
```

## 把项目配给 agent 用

目标：把「每次都要手动敲」的命令固化成具名目标，agent 只调 `gmk <目标>` 就能干活。

### 1. 确认 gmk 可用

```bash
gmk --version
```

没有就装：直接下载 Release 里的预编译二进制（无需 Go 环境），
或 `go install github.com/extrame/gmake/cmd/gmk@latest`。

### 2. 盘点项目里已有的命令

```bash
bash scripts/probe.sh
```

脚本会打印项目生态入口和候选命令。再补读 `package.json` 的 `scripts`、`Makefile`、
CI 配置（`.github/workflows/*.yml`）、`go.mod`、`pyproject.toml`、`Cargo.toml`、`pom.xml`。

把候选清单交给用户确认，不要自己拍板。候选通常落在这些语义上：装依赖、格式化、静态检查、
单元测试、构建产物、启动、发布、清理、查状态。

### 3. 设计目标（让 agent 能猜对）

gmk 没有「描述」字段，目标含义全靠命名，命名就是接口。

| 语义 | 目标名 | 说明 |
| --- | --- | --- |
| 装依赖 | `install` | 幂等，可反复跑 |
| 格式化 | `fmt` | 会改文件 |
| 静态检查 | `lint` | 只读 |
| 测试 | `test` | 全量；快速版用 `test.fast` |
| 构建 | `build` | 产出可运行物；变体用类，如 `build.prod` |
| 启动 | `run` | 接受参数，如 `gmk run --port 3000` |
| 发布 | `deploy` | 有副作用 |
| 清理 | `clean` | 有副作用，失败不阻断 |
| 状态 | `status` | 打印版本、环境、状态 |

规则：

- 名字小写、用点分层表示变体（`build.prod`）；只允许字母、数字、`_`、`-`，且以字母开头
- 只读目标（`fmt`/`lint`/`test`）可以放心让 agent 反复跑；有副作用的（`deploy`/`clean`）
  要在交付说明里单独点名
- 每个目标自身可跑：依赖只表达先后顺序，不要让同一个目标被两条依赖路径引入（会重复执行）
- 需要传参的目标必须显式引用 `$@`（全部参数）或 `$1`/`$2`（第 n 个），否则参数被丢弃

### 4. 写 GMakefile

- 文件名 `GMakefile`（区分大小写），放在项目根目录
- 从 `assets/GMakefile.template` 起步，再按项目实际命令改
- 命令必须写在花括号里的独立行：`test {` 换行 `  go test ./...` 换行 `}`；
  写成单行 `test { go test ./... }` 会被解析成 0 条命令，静默什么都不做
- 注释只写在行首：`// 注释` 或 `/* 块注释 */`；命令块里的 `#` 不是注释
- 命令前加 `-` 表示该命令失败也不中断（清理类常用）
- 变量用 `var` 指令定义，环境变量用 `env` 指令；使用它们的目标必须依赖对应类

### 5. 验证

```bash
gmk --list            # 目标清单，只解析不执行
gmk --list --json     # 结构化清单，字段固定，适合程序消费
gmk <selector>        # 实跑一个目标
```

- stderr 上的 `gmk: using <绝对路径>` 才是本次真正命中的文件；gmk 从当前目录向上查找，
  最近的优先，子目录里的同名文件会遮蔽父目录那个
- `-verbose 4` 看依赖执行顺序，`-nd` 只跑选中目标、跳过依赖

### 6. 接进 agent 执行流程

gmk 的 CLI 就是给 agent 用的接口：`--list --json` 负责「发现」，`gmk <selector>` 负责「执行」。

```bash
gmk --list --json     # 1. 先看有哪些目标、依赖什么、会跑哪些命令
gmk <selector> [参数] # 2. 再执行；参数对应 $@ / $1 / $2
```

给 agent 的调用口径：

- 执行前先列一次目标，不要凭记忆写 selector；选择器不存在时 gmk 只打印
  `selector X doesn't existed`，退出码仍是 0
- 成败看退出码，不要只看 stdout 有没有内容
- 超时由调用方控制（shell 工具自身的超时），gmk 不提供超时参数
- 某条命令失败不阻断后续 → 命令前加 `-`；失败就要中断 → 不加
- 任务输出在 stdout，gmk 自身的 `gmk: using <路径>` 在 stderr，两者分开消费
- gmk 从当前目录向上查找最近的 `GMakefile`，跨项目执行时先确认 cwd，
  再用 stderr 的 `gmk: using` 确认命中的文件

最终产物就是项目根目录的 `GMakefile`：agent 每次要构建、测试、发布，只调
`gmk <selector>` 一条命令，不用现场拼长命令。

### 7. 交付说明

写清三件事：

1. 新增或改动了哪些目标，各自做什么；把有副作用的单独标出来
2. agent 侧怎么用：`gmk <目标>` 分别对应哪个动作
3. 怎么验证：`gmk --list` 看清单，`gmk test` 实跑

## 硬约束与坑

| 现象 | 原因 | 做法 |
| --- | --- | --- |
| `test { go test ./... }` 什么都没跑 | 单行写法被解析成 0 条命令 | 命令写在花括号内的独立行 |
| `go build -o app;` 执行失败 | 分号不是分隔符，会拼进最后一个参数 | 一行一条命令，不写分号 |
| `echo hi // 注释` 把 `//` 当参数 | 注释只在行首生效 | 注释单独写一行 |
| `npm test \| tee log` 不生效 | 不经过 shell，无管道/重定向/`&&`/通配符 | 拆成两条目标，或用 `-` 前缀容忍失败 |
| 用 `$version` 得到空值 | 变量不全局自动生效 | 目标必须依赖对应 `var` 指令的类 |
| `$(pwd)` 展开成空 | `$(命令)` 只在命令含空格、`)` 落在独立词上时才执行 | 用多词命令，如 `$(git rev-parse HEAD)`；单词命令会静默变空 |
| `gmk run a b` 参数没进去 | 参数不会被自动附加 | 命令里显式写 `$@` 或 `$1` |
| `gmk build` 跑出了 `build.prod` | 选择器按类型匹配，命中该类型全部指令 | 依赖写精确名称，或用类区分变体 |
| `gmk`（无参数）执行了 `deploy` | 无参数时执行文件里最后一个指令 | agent 一律显式传选择器 |
| 选择器写错却退出码 0 | 选择器不存在只打印提示，不改退出码 | 检查 stdout 里的 `doesn't existed`，别只看退出码 |
| 属性值以数字开头时失效 | 名称、类、ID、属性名、属性值均只允许字母、数字、`_`、`-`，且以字母开头 | 属性值别以数字开头 |
| `import` / `file` / `--watch` 不生效 | 尚未实现 | 不要使用 |
| `$currentDir` 之外找不到文件 | gmk 从当前目录向上查找 `GMakefile`，执行时切到该文件目录 | 跨项目执行先确认 cwd |

## 验证清单

- [ ] 无分号；注释只写在行首；命令写在花括号内的独立行
- [ ] 使用 `$变量` 的指令已依赖对应 `var` 指令
- [ ] 需要接收命令行参数的指令已用 `$@` 或 `$1` 引用
- [ ] `gmk --list --json` 能看到全部目标，依赖与命令符合预期
- [ ] 只读目标实跑通过
- [ ] 用到 `$(命令)` 的指令已实跑确认替换结果
- [ ] 选择器能匹配到预期指令（`gmk -verbose 4 <selector>`）
- [ ] stderr 的 `gmk: using` 指向本项目的 GMakefile
- [ ] 交付说明里写清了每个目标对应 agent 的哪个动作
