/* Definition section */
%code requires {
    # define YYLTYPE_IS_DECLARED 1
    # define YYLTYPE_IS_TRIVIAL 1
}

%{
    #include "compiler_util.h"
    #include "main.h"
    #include "expression.h"
    #include "value_data.h"
    #include "scope.h"
    #include "control/for.h"
    #include "control/if.h"
    #include "control/while.h"
    #include "control/function.h"
%}

%define parse.error custom
%locations

/* Variable or self-defined structure */
%union {
    ObjectType var_type;

    bool b_var;
    ScientificNotation n_var;
    char *s_var;

    Object obj_val;
    ValueData val_data;

    FuncCallInfo* func_call;

    bool exp_left;
    ExpOp exp_op;
}
/* Token — quick start 最小集合，實作各規則時依需要自行補充 */
%token COMMENT END
%token HERE_ARE HERE_IS_A SAID NAME_IT
%token PRINT TO_CALL CALL INDEX PUSH LENGTH THOSE TAKE
%token RETURN WHIL_TRUE FOR TIMES BREAK WHILE_TRUE 

%token IS_THUS TOPIC SET PAST
%token EXP_LOGIC_OP EXP_MATH_OP EXP_MATH_MOD_OP

%token IF ITS ELSE_IF ELSE

%token TO_PERFORM_FUNC REQUIRE_ARGS FUNC_BEGIN FUNC_END_FOR FUNC_END 

%token <n_var> NUMBER_LIT
%token <b_var> BOOL_LIT
%token <var_type> VAR_TYPE VAR_TYPE_FUNC
%token <s_var> STR_LIT IDENT
%token <exp_left> EXP_PREPOSITION

/* %left 範例 — ValueStmt 實作時視衝突補充 */
%left INDEX

/* Nonterminal with return — 實作子規則時依需要自行補充 */
%type <val_data> CreateValueDataListStmt
%type <obj_val> ValueLiteralStmt VariableStmt LitOrVarStmt ValueStmt
%type <obj_val> ExpressionStmt PushStmt CallStmt
%type <val_data> TakeStmt

/* For Return — 用於已提供的 ReturnStmt，詳見 YACC_CHEATSHEET.md §優先序宣告 */
%nonassoc LOWER_THAN_EXPR
%nonassoc RETURN

/* Yacc will start at this nonterminal */
%start Program
%%
/* Grammar section */

/* Scope */
Program
    : GlobalScopeStmt
;

GlobalScopeStmt
    : BodyListStmt
;

/* Scope Body */
BodyListStmt
    : BodyListStmt BodyStmt
    |
;

BodyStmt
    : COMMENT STR_LIT
    | OperationStmt
    | ConditionStmt
    | FunctionStmt
;

/* 注意：BodyStmt 的子規則都不可為「可空(nullable)」，否則
 * BodyListStmt: BodyListStmt BodyStmt 會用空 BodyStmt 無限規約而卡死。
 * FunctionStmt 因此必須以函式定義 token 開頭（見下方），不能是 ε。 */

/* Function */
/* TODO: 函式定義
 * 登錄函式符號、推入 context/scope、逐一登錄參數、結束後彈出。
 * 函式：func_define, func_defineBody, func_defineBodyEnd, func_defineAddParam
 * 注意：參數型別需透過 $<var_type>0 跨規則傳遞；參數列與參數名稱各自是一層規則
 */
/* 函式定義：
 *   吾有一術。名之曰「X」。欲行是術。必先得 N 型。曰「p」...。乃行是術曰。
 *     <body 含 乃得 ...>
 *   是謂「X」之術也。
 * func_define 登錄函式符號並 push 新 context/scope；func_defineBodyEnd 收尾並彈出。 */
FunctionStmt
    : HERE_ARE NUMBER_LIT VAR_TYPE_FUNC NAME_IT IDENT
      { $<obj_val>$ = func_define(&$<n_var>2, $<s_var>5); }   /* $6 = funcObj */
      TO_PERFORM_FUNC FunctionArgsStmt FUNC_BEGIN
      { func_defineBody(); }
      BodyListStmt
      FUNC_END_FOR IDENT FUNC_END
      { func_defineBodyEnd(&$<obj_val>6, $<s_var>13); }
;

/* 參數宣告：必先得 N 型 後接一串「曰 名」。型別經 $<var_type>0 傳給名稱列。可重複、可省略。 */
FunctionArgsStmt
    : /* empty：無參數 */
    | FunctionArgsStmt REQUIRE_ARGS NUMBER_LIT VAR_TYPE FunctionArgListStmt
;

FunctionArgListStmt
    : SAID IDENT { func_defineAddParam($<var_type>0, $<s_var>2); }
    | FunctionArgListStmt SAID IDENT { func_defineAddParam($<var_type>0, $<s_var>3); }
;

/* Condition and Operation */
/* TODO: 控制流（FOR / WHILE / IF-ELSEIF-ELSE）
 * 三種分支，每種都有對應的開始與結束 IR 呼叫。
 * 函式：code_forLoop/End, code_whileLoopStart/End, code_if, code_elseIfLabel, code_elseIf, code_else, code_ifEnd
 * 注意：else-if 與 else 皆為可選；IF 結構由三個子規則組成
 */
/* 若 COND 者 BODY [或若 COND 者 BODY]... [若非 BODY] 也
 * - 條件 ExpressionStmt 算出 i1 暫存器後由 code_if/code_elseIf 取用
 * - elseif 的條件要在「前一段 false 區塊」內求值：故先 code_elseIfLabel(開 false 區塊)，
 *   再求值 ExpressionStmt，最後 code_elseIf(換 scope + 條件跳轉) */
ConditionStmt
    : IfClause ElseIfClauses ElseClauseOpt END { code_ifEnd(); }
    /* 恆為是 ... 云云：無窮 while（靠內部 乃止 break 跳出） */
    | WHILE_TRUE { code_whileLoopStart(); } BodyListStmt END { code_whileLoopEnd(NULL); }
    /* 為是 N 遍 ... 云云：計次 for */
    | FOR ValueStmt TIMES { code_forLoop(&$<obj_val>2); } BodyListStmt END { code_forLoopEnd(NULL); }
;

IfClause
    : IF ExpressionStmt TOPIC { code_if(&$<obj_val>2); } BodyListStmt
;

ElseIfClauses
    : /* empty */
    | ElseIfClauses ElseIfClause
;

ElseIfClause
    : ELSE_IF { code_elseIfLabel(); } ExpressionStmt TOPIC { code_elseIf(&$<obj_val>3); } BodyListStmt
;

ElseClauseOpt
    : /* empty */
    | ELSE { code_else(); } BodyListStmt
;

/* TODO: 各種操作語句
 * 涵蓋變數宣告、命名、賦值、函式呼叫、陣列 push、印出、return。
 * 函式：object_ValueDataList*, code_createVariable, code_assign, code_stdoutPrint,
 *       code_arrayPush, code_return, code_returnValue,
 *       func_callInit, func_callArgAdd, func_call, func_takeAndCall
 * 注意：函式呼叫分前置（施）與後置（以施）兩種；mid-rule action 用 $0 傳遞中間值；
 *       呼叫結果後可接命名、return、print 或省略
 */
OperationStmt
    : CreateValueDataListStmt ValueLiteralOrLastStmt VariableDefineStmt
      /* $1 = val_data；mid-rule action 將 $2 加入容器；VariableDefineStmt 透過 $<val_data>0 取容器 */
    | CreateValueDataListStmt ValueLiteralOrLastStmt PRINT{
        /* 印出語句：呼叫 code_stdoutPrint */
        code_stdoutPrint(&$<val_data>1, true);
    }
    | CreateValueDataListStmt ValueLiteralStmt {object_ValueDataListAdd(&$<val_data>1, &$<obj_val>2, &@2); $<val_data>$ = $<val_data>1;} VariableDefineStmt  // with value
    | CreateValueDataListStmt ValueLiteralStmt {object_ValueDataListAdd(&$<val_data>1, &$<obj_val>2, &@2);}  PRINT{
        code_stdoutPrint(&$<val_data>1, true);
    }
    | CreateValueDataListStmt { object_ValueDataListAddDefaults(&$<val_data>1, &@1); $<val_data>$ = $<val_data>1;} VariableDefineStmt // no value
    | PAST VariableStmt TOPIC SET ValueStmt IS_THUS{
        /* 賦值：昔之X者今Y是矣 → X = Y。
         * set 的 verbose 位置取全域 yylloc：
         *   - src 是算式結果(其/REGISTER) → 參考把 set 標在目的變數(X)，故設 yylloc=@2(dest)
         *   - src 是一般值/變數 → 維持規則尾端(IS_THUS)位置 */
        if ($<obj_val>5.type == OBJECT_TYPE_REGISTER)
            yylloc = @2;
        code_assign(&$<obj_val>2, &$<obj_val>5);
    }
    | ExpressionStmt {
        ScientificNotation one = {.type=I32,.fraction=1,.fractionLen=1,.exp=0};
        object_ValueDataListCreate(object_getValueType(&$<obj_val>1), &one, &$<val_data>$);
        object_ValueDataListAdd(&$<val_data>$, &$<obj_val>1, &@1);
    } VariableDefineStmt
    | ExpressionStmt
    /* 算式/索引/長度結果直接印出：包成單值容器後 code_stdoutPrint */
    | ExpressionStmt PRINT {
        ValueData vd;
        ScientificNotation one = {.type = I32, .fraction = 1, .fractionLen = 1, .exp = 0};
        object_ValueDataListCreate(object_getValueType(&$<obj_val>1), &one, &vd);
        object_ValueDataListAdd(&vd, &$<obj_val>1, &@1);
        code_stdoutPrint(&vd, true);
        object_ValueDataListFree(&vd);
    }
    /* 充 ARR 以 V 以 V ...：逐一 push 進陣列 */
    | PushStmt
    /* 乃止：跳出最近的迴圈 */
    | BREAK { code_break(); }
    /* 乃得 X：函式回傳值 X */
    | RETURN ValueStmt { code_return(&$<obj_val>2); }
    /* 取...以施...：後置呼叫，結果接 名之曰 / 乃得 / 書之 */
    | TakeStmt VariableDefineStmt
    | TakeStmt RETURN { code_returnValue(&$<val_data>1); }
    | TakeStmt PRINT { code_stdoutPrint(&$<val_data>1, true); }

    
    ;

CreateValueDataListStmt
    : HERE_IS_A VAR_TYPE{
        // Write var_type + number of variable into ValData (which is $$ here) 吾有一數（HERE_IS_A）
        object_ValueDataListCreate($<var_type>2, NULL, &$$);
    }
    | HERE_ARE NUMBER_LIT VAR_TYPE{
        // 吾有三數
        object_ValueDataListCreate($<var_type>3, &$<n_var>2, &$$);
    }
;

/* VariableDefineStmt — 命名，不需回傳值
語法	token 序列	說明
名之曰「甲」	NAME_IT IDENT	第一個名稱
曰「乙」	SAID IDENT	後續名稱（多值宣告時重複） */
VariableDefineStmt
    : NAME_IT IDENT {code_createVariable(&$<val_data>0, $<s_var>2);}
    | VariableDefineStmt SAID IDENT {code_createVariable(&$<val_data>0, $<s_var>3);}
;

/* Expressions */
/* TODO: 運算式（四則/邏輯，鏈式）
 * 函式：code_expression/Mod, code_expressionChain/Mod
 * 注意：鏈式第一項用 code_expression，後續用 code_expressionChain；需更新 ctx -> last_result
 */
ExpressionChainStmt
    :
;

ExpressionStmt
    : EXP_MATH_OP ValueStmt EXP_PREPOSITION ValueStmt {
        $$ = code_expression($<exp_op>1, $<exp_left>3, &$<obj_val>2, &$<obj_val>4, &@2, &@4);
        ctx->last_result = $$;
    }
    | EXP_MATH_OP ValueStmt EXP_PREPOSITION ValueStmt EXP_MATH_MOD_OP {
    // Object code_expressionMod(ExpOp dop, ExpOp eop, bool op_left, Object *a, Object *b, YYLTYPE *dopLoc, YYLTYPE *eopLoc)
        $$ = code_expressionMod($<exp_op>1, $<exp_op>5, $<exp_left>3, &$<obj_val>2, &$<obj_val>4, &@2, &@4);
        ctx->last_result = $$;
    }
    /* 中綴比較：A 大於 B → A > B（左運算元在左，opLeft=true）。
     * 多一條左遞迴(可串接)讓本狀態出現 shift/reduce 抉擇，
     * 強迫 parser 先讀進後一個 token(者)再規約 → exp 的 verbose 位置才與參考一致。 */
    | ValueStmt EXP_LOGIC_OP ValueStmt {
        /* exp 的 verbose 位置：參考標在比較式「後一欄」(即後續 token 起點)。
         * 此規則是預設規約(未讀前瞻)，yylloc 停在右運算元；手動移到其結尾下一欄。 */
        yylloc.first_line = @3.last_line;
        yylloc.first_column = @3.last_column + 1;
        $$ = code_expression($<exp_op>2, true, &$<obj_val>1, &$<obj_val>3, &@1, &@3);
        ctx->last_result = $$;
    }
    | ExpressionStmt EXP_LOGIC_OP ValueStmt {
        yylloc.first_line = @3.last_line;
        yylloc.first_column = @3.last_column + 1;
        $$ = code_expression($<exp_op>2, true, &$<obj_val>1, &$<obj_val>3, &@1, &@3);
        ctx->last_result = $$;
    }
    /* 邏輯：夫 A B 中有陽乎/中無陰乎 → A || B / A && B */
    | THOSE ValueStmt ValueStmt EXP_LOGIC_OP {
        $$ = code_expression($<exp_op>4, true, &$<obj_val>2, &$<obj_val>3, &@2, &@3);
        ctx->last_result = $$;
    }
    /* 夫 X：把單一值(可含後綴索引/長度)當作運算式（如 夫「五音」之長。書之） */
    | THOSE ValueStmt {
        $$ = $2;
        ctx->last_result = $$;
    }
    /* 前置函式呼叫的回傳值可當運算式（施「X」於 N。書之 / 名之曰...） */
    | CallStmt {
        $$ = $1;
        ctx->last_result = $$;
    }
;

ExpressionNextStmt
    :
;

/* List of defines 曰一。曰二。*/
ValueLiteralOrLastStmt
    : LitOrVarStmt {
        object_ValueDataListAdd(&$<val_data>0, &$<obj_val>1, &@1); $<val_data>$ = $<val_data>0;
    }
    | ValueLiteralOrLastStmt LitOrVarStmt{
        // ValueData* valueData(container, dest), Object* obj(the value to be aded), tokenLoc(source of value)
        object_ValueDataListAdd(&$<val_data>0, &$<obj_val>2, &@2); $<val_data>$ = $<val_data>0;
    }
;

/* Value */
/* TODO: 值、字面值、變數查找
 * 函式：object_createStr/Number/Bool, scope_findSymbol, object_getIndex, code_getLength
 * 注意：ITS 取 ctx->last_result；陣列索引與長度為 ValueStmt 的延伸形式
 */
ValueStmt
    : ValueLiteralStmt {$$ = $1;}
    | VariableStmt {$$ = $1;}
    | ITS {$$ = ctx->last_result;}
    /* 後綴索引/長度（夫 為可選前綴，見 ExpressionStmt）：X之Y / X之長 */
    | ValueStmt INDEX ValueStmt {
        /* index 的 verbose 位置標在索引值處（@3）；用後還原 yylloc，
         * 以免覆蓋掉已讀進的前瞻 token（否則會洩漏到下一條 log 的位置）。 */
        YYLTYPE _save = yylloc; yylloc = @3;
        $$ = object_getIndex(&$<obj_val>1, &$<obj_val>3, &@1, &@3);
        yylloc = _save;
        ctx->last_result = $$;
    }
    | ValueStmt LENGTH {
        $$ = code_getLength(&$<obj_val>1, &@1);
        ctx->last_result = $$;
    }
;

/* semantic action: $$ = $2（pass-through） */
/* 曰 「Var_Name」| 曰{num|bool|str}  */
LitOrVarStmt
    : SAID ValueLiteralStmt {$$ = $2;}
    | SAID VariableStmt {$$ = $2;}
    | SAID ExpressionStmt {$$ = $2;}
;

/* 不含 SAID；留在上層規則 */
ValueLiteralStmt
    : NUMBER_LIT { $$ = object_createNumber(&$<n_var>1);}
    | BOOL_LIT { $$ = object_createBool($<b_var>1);}
    | STR_LIT { $$ = object_createStr($<s_var>1);}
;

/* 「甲」（變數引用）	IDENT	scope_findSymbol($<s_var>1) */
VariableStmt
    : IDENT {$$ = scope_findSymbol($<s_var>1);}
;

/* 充 ARR 以 V [以 V]...：把多個值依序 push 進同一個陣列。
 * $$ 帶著陣列 Object 往後傳，讓遞迴條每次都對同一陣列 push。 */
PushStmt
    : PUSH VariableStmt EXP_PREPOSITION ValueStmt {
        /* push 的 verbose 位置標在被加入的值處（@4）；用後還原 yylloc，避免洩漏到下一條 log */
        YYLTYPE _save = yylloc; yylloc = @4;
        code_arrayPush(&$<obj_val>2, &$<obj_val>4, &@4);
        yylloc = _save;
        $$ = $2;
    }
    | PushStmt EXP_PREPOSITION ValueStmt {
        YYLTYPE _save = yylloc; yylloc = @3;
        code_arrayPush(&$<obj_val>1, &$<obj_val>3, &@3);
        yylloc = _save;
        $$ = $1;
    }
;

/* 前置呼叫：施 FUNC 於 ARG [於 ARG]...
 * func_callInit 建呼叫上下文（$<func_call>），逐一 func_callArgAdd，最後 func_call。$$ = 單一回傳值。 */
CallStmt
    : CALL VariableStmt { $<func_call>$ = func_callInit(&$<obj_val>2); } CallArgList {
        ValueData ret = {0};
        func_call($<func_call>3, &$<obj_val>2, &ret, &@1);
        Object* r = object_ValueDataListPop(&ret);
        $$ = r ? *r : (Object){OBJECT_TYPE_UNDEFINED, .value = {}};
    }
;

CallArgList
    : EXP_PREPOSITION ValueStmt {
        func_callArgAdd($<func_call>0, &$<obj_val>2, &@2);
    }
    | CallArgList EXP_PREPOSITION ValueStmt {
        func_callArgAdd($<func_call>0, &$<obj_val>3, &@3);
    }
;

/* 後置呼叫：<值來源> 取 N 以施 FUNC
 *   - 來源一：吾有 N 數。曰...（多值容器） → 取 N 個當引數
 *   - 來源二：單一運算式結果 → 包成一元容器
 * func_takeAndCall 從容器取出 N 個引數呼叫，呼叫後容器改裝回傳值。
 * $$ = 裝著回傳值的容器，供其後 名之曰 / 乃得 取用。 */
TakeStmt
    : CreateValueDataListStmt ValueLiteralOrLastStmt TAKE NUMBER_LIT TO_CALL VariableStmt {
        func_takeAndCall(&$<n_var>4, &$<obj_val>6, &$<val_data>1, &@5);
        $$ = $<val_data>1;
    }
    | ExpressionStmt TAKE NUMBER_LIT TO_CALL VariableStmt {
        ValueData vd;
        ScientificNotation one = {.type = I32, .fraction = 1, .fractionLen = 1, .exp = 0};
        object_ValueDataListCreate(object_getValueType(&$<obj_val>1), &one, &vd);
        object_ValueDataListAdd(&vd, &$<obj_val>1, &@1);
        func_takeAndCall(&$<n_var>3, &$<obj_val>5, &vd, &@4);
        $$ = vd;
    }
;

%%

#include "compiler.h"
