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
%type <obj_val> ExpressionStmt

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

/* Function */
/* TODO: 函式定義
 * 登錄函式符號、推入 context/scope、逐一登錄參數、結束後彈出。
 * 函式：func_define, func_defineBody, func_defineBodyEnd, func_defineAddParam
 * 注意：參數型別需透過 $<var_type>0 跨規則傳遞；參數列與參數名稱各自是一層規則
 */
FunctionStmt
    : 
;

FunctionArgsStmt
    :
;

FunctionArgListStmt
    :
;

/* Condition and Operation */
/* TODO: 控制流（FOR / WHILE / IF-ELSEIF-ELSE）
 * 三種分支，每種都有對應的開始與結束 IR 呼叫。
 * 函式：code_forLoop/End, code_whileLoopStart/End, code_if, code_elseIfLabel, code_elseIf, code_else, code_ifEnd
 * 注意：else-if 與 else 皆為可選；IF 結構由三個子規則組成
 */
ConditionStmt
    :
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
        code_assign(&$<obj_val>2, &$<obj_val>5);
    }
    | ExpressionStmt {
        ScientificNotation one = {.type=I32,.fraction=1,.fractionLen=1,.exp=0};
        object_ValueDataListCreate(object_getValueType(&$<obj_val>1), &one, &$<val_data>$);
        object_ValueDataListAdd(&$<val_data>$, &$<obj_val>1, &@1);
    } VariableDefineStmt
    | ExpressionStmt

    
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
        $$ = code_expressionMod($<exp_op>1, $<exp_op>5, &$<exp_left>3, &$<obj_val>2, &$<obj_val>4, &@2, &@4);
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

%%

#include "compiler.h"
