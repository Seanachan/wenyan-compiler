//
// Created by WavJaby on 2026/03/26.
//

#include "for.h"

#include <WJCL/string/wjcl_string.h>

#include "lib/code_gen.h"
#include "compiler_util.h"

// for 迴圈（計次）LLVM 佈局見 LLVM_IR_CHEATSHEET.md §phi 節點（for 迴圈）：
//   loop<id>.entry → loop<id>.header(phi + icmp slt) → loop<id>.body → loop<id>.update → loop<id>.exit
// 計數器 %loop<id>.i 用 phi 節點維護（SSA），每圈在 update 區塊 +1。

bool code_forLoop(Object* src) {
    if (src->type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;

    compilerLog("> (for loop, count: %s)\n", object_print(src));

    // 1. 推入 for scope（先 log for loop 再 push，順序對齊參考輸出）
    ScopeData* scope = scope_pushType(SCOPE_FOR_LOOP);
    const int id = scope->id;

    // 計數器固定用 i32；把次數運算元升級到 i32
    scope->u.forLoop.symbol.type = OBJECT_TYPE_I32;
    const char* ty = objectType2llvmType[OBJECT_TYPE_I32];
    char count[MAX_NAME_LENGTH];
    Object reg = object_loadRegAndPromote(src, OBJECT_TYPE_I32, count, MAX_NAME_LENGTH);
    if (reg.type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;

    // 2. entry → header → phi → icmp → 條件跳轉 → body
    buffPrintln(&ctx->code, "br label %%loop%d.entry", id);
    buffPrintlnS(&ctx->code, "loop%d.entry:", id);
    buffPrintln(&ctx->code, "br label %%loop%d.header", id);
    buffPrintlnS(&ctx->code, "loop%d.header:", id);
    buffPrintln(&ctx->code,
                "%%loop%d.i = phi %s [ 0, %%loop%d.entry ], [ %%loop%d.i.next, %%loop%d.update ]",
                id, ty, id, id, id);
    buffPrintln(&ctx->code, "%%loop%d.cond = icmp slt %s %%loop%d.i, %s", id, ty, id, count);
    buffPrintln(&ctx->code, "br i1 %%loop%d.cond, label %%loop%d.body, label %%loop%d.exit", id, id, id);
    buffPrintlnS(&ctx->code, "loop%d.body:", id);

    if (src->type == OBJECT_TYPE_SYMBOL)
        object_free(&reg);
    object_free(src);
    return false;
FAILED:
    object_free(src);
    return true;
}

bool code_forLoopEnd(Object* obj) {
    ScopeData* scope = scope_peek();
    const int id = scope->id;
    const char* ty = objectType2llvmType[scope->u.forLoop.symbol.type];

    // body 結束 → update（計數器 +1）→ 回 header；exit 為迴圈後繼續點
    buffPrintln(&ctx->code, "br label %%loop%d.update", id);
    buffPrintlnS(&ctx->code, "loop%d.update:", id);
    buffPrintln(&ctx->code, "%%loop%d.i.next = add nsw %s %%loop%d.i, 1", id, ty, id);
    buffPrintln(&ctx->code, "br label %%loop%d.header", id);
    buffPrintlnS(&ctx->code, "loop%d.exit:", id);

    scope_dump();
    compilerLog("< (for loop end)\n");
    return false;
}
