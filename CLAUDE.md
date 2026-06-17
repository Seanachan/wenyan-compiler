# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

NCKU 1142 Compiler Construction **HW2** — a compiler that translates wenyan-lang
(文言文) source (`.wy`) into LLVM IR, then native executables. It builds on the
HW1 Flex lexer. This is a **fill-in-the-blank assignment**: the framework, libs,
and runtime are complete; specific functions and the entire Bison grammar are
left as TODO. See `README.md` for the per-function spec and Quick Start.

## Build & test

Run everything from this directory (`NCKU_Compiler_HW2/`).

```bash
git submodule update --init   # once after clone — pulls lib/utf8.c and lib/WJCL

./test/test.sh                # configure + build + run all tests + print score /100
./test/test.sh -n             # skip rebuild (use after first build)
./test/test.sh -f 00_快速入門  # run a single test by filename substring
./test/test.sh -s             # stop on first failure
./test/test.sh -i             # interactive paged diff on failures
./test/test.sh -e             # English verbose mode (rebuilds with -DVERBOSE_EN=ON)
```

Manual build (what `test.sh` wraps):

```bash
cmake -B build -S .
cmake --build build
cmake --build build --target gen   # regenerate test/**/*.verbose + *.expected reference files
```

Requires `cmake` ≥3.10, `flex`, `bison` ≥3.6 (≥3.8 gives `-Wcounterexamples`
shift/reduce hints), `gcc` (C11), and `llvm`/`llc` 14 in PATH.

## The two binaries

The build produces **two** executables in `build/`:

- **`wy`** — the compiler itself. `wy [-v] [-l] [-x] [-c] <in.wy> [out.ll]`.
  Lexes + parses + emits LLVM IR to the `.ll` file. `-v` prints the verbose
  semantic log (the thing Part 1 of the test diffs), `-l` prints lexer tokens,
  `-x` lexes only, `-c` colorizes.
- **`wyc`** — end-user CLI wrapper (`src/wyc.c`). Shells out: `wy` → `llc`
  (`-opaque-pointers` auto-added on LLVM 14) → `gcc` (links `-lwenyan-runtime
  -lm`) to produce a native executable. Needs `llc` and `gcc` on PATH at runtime.

`test.sh` Part 1 runs `wy -v` and diffs the verbose log against `*.verbose`;
Part 2 runs `wyc` then executes the binary and diffs stdout against `*.expected`.
Scoring is per-test (point values hard-coded in `test.sh`): 61 verbose + 39
runtime = 100. Test `00_快速入門` is unscored practice.

## Architecture

**Single-pass, syntax-directed IR generation — there is no AST.** Bison semantic
actions in `compiler.y` call `code_*` functions as the input is reduced, and
those functions append LLVM IR lines directly to the current scope's output
buffer. Understanding this is the key to the whole codebase:

```
compiler.l (Flex)  ──tokens+yylval──►  compiler.y (Bison)
                                          │  semantic actions call code_*()
                                          ▼
                       ctx->code : ByteBuffer  ◄── buffPrintln(&ctx->code, ...)
                                          │
                       writeOutputHeader()/writeOutputMain()  (main.c)
                                          ▼
                                      out.ll (LLVM IR)
```

Core state and value types (full layout in `README.md` §關鍵資料結構速查):

- **`CompilerContext` (`ctx`)** — holds the scope stack, `variableCount`,
  `registerCount`, and the `code` ByteBuffer. Functions get their own context.
- **`ScopeData`** — one symbol table (`map<char*, SymbolData*>`) per lexical
  scope (MAIN / FUNCTION / FOR_LOOP / IF_STMT …), kept on a stack.
- **`SymbolData`** — a declared variable/function: type, name, LLVM `index`,
  optional `funcInfo`.
- **`Object`** — the yacc semantic value (`%union` member `obj_val`). Wraps a
  literal, a SYMBOL (→ symbol table), or a REGISTER. Nearly every value must
  pass through **`object_nameLiteralOrLoadReg`** (or its type-promoting wrapper
  `object_loadRegAndPromote`) to become a string usable as an LLVM IR operand —
  this function is central and partially TODO.
- **`ValueData`** — container for wenyan's multi-value declarations
  (`吾有三數。曰一。曰二。曰三`).

Closure capture is **already implemented**; `scope_findSymbol`'s cross-context
capture branch is provided, and you only fill the `searchCtx == ctx` case.

## What is yours to implement

Files marked ✏️ in `README.md` §檔案分工 are TODO; ✅ are complete — **do not
reimplement `lib/`, `wy_rt/`, or anything marked ✅**. The assignment is staged
over four weeks, which maps onto the numbered tests:

| Week | Tests | Focus | Main files |
|------|-------|-------|------------|
| W1 | `01` | declarations, naming, print | `compiler.y`, `main.c`, `object.c`, `value_data.c` |
| W2 | `02`–`05` | assignment, string/arithmetic expressions | `expression.c`, `main.c` (`code_assign`) |
| W3 | `06`–`11` | control flow (if / for / while), arrays | `control/{if,for,while}.c` |
| W4 | `12`, 殿試 | functions, closures | `compiler.y` function rules (`control/function.c` C side is provided) |

`compiler.l` is mostly done but each rule must **set `yylval` and `return
TOKEN`** (not just `lexerLog`); match fields against the `%union`/`%token`
declarations at the top of `compiler.y`. Two changes vs HW1: add `以施` →
`TO_CALL`, and let `乃得` take an optional trailing `矣`. (As of now the working
copy of `compiler.l` still has many rules that only `lexerLog` without
returning — that conversion is incomplete.)

## Conventions & gotchas

- **IR output**: `buffPrintln(&ctx->code, fmt, ...)` — a literal `%` in the
  format must be written `%%`; indentation is added automatically per scope depth.
- **Errors**: use `yyerrorf(...)` / `yyerrorlf(..., &@N)`, never `printf`. They
  set `compileError` but do **not** stop the parse — add `YYABORT` yourself.
- **Symbols**: `scope_addSymbol` `strdup`s the name and increments
  `ctx->variableCount` itself — callers must not free the name or bump the count.
- **Memory rule for `object_nameLiteralOrLoadReg`**: the return value is
  newly-allocated (free it with `object_free`) only when the input is a
  `SYMBOL`; otherwise it's a borrow — see the table in `README.md`.
- All provided code (including `.h`, `lib/`, runtime, lexer) is fair game to
  modify; the only hard requirement is that `wyc` builds and tests pass.

## Reference docs in-repo

- `README.md` — full fill-in spec, framework-function cheatsheet, Quick Start walkthrough.
- `YACC_CHEATSHEET.md` — `$<type>N`, `$0`/`$-1`, mid-rule actions, shift/reduce debugging.
- `LLVM_IR_CHEATSHEET.md` — IR instruction reference, phi nodes, if/for/while block layout.
- Assignment writeup: <https://hackmd.io/@WavJaby/NCKU_1142_COMPILER_HW2>
