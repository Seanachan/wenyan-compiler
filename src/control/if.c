//
// Created by Wavjaby on 2026/3/26.
//

#include "if.h"

#include <WJCL/string/wjcl_string.h>

#include "lib/code_gen.h"
#include "compiler_util.h"

// if / elseif / else 的 LLVM 標籤佈局見 LLVM_IR_CHEATSHEET.md §if / elseif / else 結構：
//   if<id>.true / if<id>.false / if<id>.elseif<n>.true / .false / if<id>.endif
// ifInfo.elseifCount = 目前已建立到第幾個 elseif（0 起），containsElse = 是否有 else。

inline bool code_if(Object* src) {
    compilerLog("> (if)\n");
    // 1. 取得條件運算元字串（條件已是 i1 暫存器）
    char cond[MAX_NAME_LENGTH];
    Object reg = object_nameLiteralOrLoadReg(src, cond, MAX_NAME_LENGTH);
    if (reg.type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;
    // 2. 推入 if scope，初始化 elseifCount / containsElse
    ScopeData* scope = scope_pushType(SCOPE_IF_STMT);
    scope->u.ifInfo.elseifCount = 0;
    scope->u.ifInfo.containsElse = false;
    // 3. 條件跳轉：成立跳 true，否則跳 false
    buffPrintln(&ctx->code, "br i1 %s, label %%if%d.true, label %%if%d.false",
                cond, scope->id, scope->id);
    // 4. true 區塊入口標籤（label 用 buffPrintlnS，外層縮排）
    buffPrintlnS(&ctx->code, "if%d.true:", scope->id);

    if (src->type == OBJECT_TYPE_SYMBOL)
        object_free(&reg);
    object_free(src);
    return false;
FAILED:
    object_free(src);
    return true;
}

inline bool code_elseIfLabel() {
    // 在 ELSE_IF 一出現時呼叫：結束前一個 if/elseif 分支本體，並開出前一段的 false 區塊
    // （elseif 的條件 IR 會接著被產生到這個 false 區塊裡）
    ScopeData* scope = scope_peek();
    const int id = scope->id;
    const int n = scope->u.ifInfo.elseifCount;
    // 1. 前一段本體結束 → 無條件跳到 endif 匯合點
    buffPrintln(&ctx->code, "br label %%if%d.endif", id);
    // 2. 前一段的 false 標籤：第一個 elseif 時為 if.false，之後為 elseif<n-1>.false
    if (n == 0)
        buffPrintlnS(&ctx->code, "if%d.false:", id);
    else
        buffPrintlnS(&ctx->code, "if%d.elseif%d.false:", id, n - 1);
    return false;
}

inline bool code_elseIf(Object* src) {
    // 在 TOPIC(者) 處呼叫：此時 elseif 條件 IR 已產生（在前一段 false 區塊內）
    // 1. 取出舊 scope 的 id / elseifCount，dump 掉舊 scope
    ScopeData* old = scope_peek();
    const int id = old->id;
    const int n = old->u.ifInfo.elseifCount;  // 本 elseif 的索引
    scope_dump();
    // 2. 印出 else if，推入同 id 的新 scope，elseifCount + 1
    compilerLog("> (else if)\n");
    ScopeData* scope = scope_pushId(SCOPE_IF_STMT, id);
    scope->u.ifInfo.elseifCount = n + 1;
    scope->u.ifInfo.containsElse = false;
    // 3. 條件跳轉 + elseif true 區塊入口
    char cond[MAX_NAME_LENGTH];
    Object reg = object_nameLiteralOrLoadReg(src, cond, MAX_NAME_LENGTH);
    if (reg.type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;
    buffPrintln(&ctx->code, "br i1 %s, label %%if%d.elseif%d.true, label %%if%d.elseif%d.false",
                cond, id, n, id, n);
    buffPrintlnS(&ctx->code, "if%d.elseif%d.true:", id, n);

    if (src->type == OBJECT_TYPE_SYMBOL)
        object_free(&reg);
    object_free(src);
    return false;
FAILED:
    object_free(src);
    return true;
}

inline bool code_else() {
    // 在 ELSE(若非) 處呼叫：結束前一段分支，開出 else 區塊（沿用前一段的 false 標籤）
    ScopeData* old = scope_peek();
    const int id = old->id;
    const int n = old->u.ifInfo.elseifCount;
    scope_dump();
    compilerLog("> (else)\n");
    // 1. 前一段本體結束 → 跳 endif
    buffPrintln(&ctx->code, "br label %%if%d.endif", id);
    // 2. else 區塊入口 = 前一段的 false 標籤
    if (n == 0)
        buffPrintlnS(&ctx->code, "if%d.false:", id);
    else
        buffPrintlnS(&ctx->code, "if%d.elseif%d.false:", id, n - 1);
    // 3. 推入同 id 新 scope，標記 containsElse
    ScopeData* scope = scope_pushId(SCOPE_IF_STMT, id);
    scope->u.ifInfo.elseifCount = n;
    scope->u.ifInfo.containsElse = true;
    return false;
}

inline bool code_ifEnd() {
    // 在 END(也) 處呼叫：依分支組成收尾，產生匯合點
    ScopeData* scope = scope_peek();
    const int id = scope->id;
    const int n = scope->u.ifInfo.elseifCount;
    const bool hasElse = scope->u.ifInfo.containsElse;

    if (hasElse) {
        // 有 else：本體結束跳 endif，endif 為匯合點
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.endif:", id);
    } else if (n == 0) {
        // 純 if（無 elseif 無 else）：本體結束直接落到 false 標籤
        buffPrintln(&ctx->code, "br label %%if%d.false", id);
        buffPrintlnS(&ctx->code, "if%d.false:", id);
    } else {
        // 有 elseif 無 else：最後一個 elseif 的 false 標籤 + endif 匯合點
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.elseif%d.false:", id, n - 1);
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.endif:", id);
    }

    scope_dump();
    compilerLog("< (if end)\n");
    return false;
}
