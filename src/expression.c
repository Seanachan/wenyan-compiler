#include "expression.h"

#include "lib/code_gen.h"
#include "compiler_util.h"
#include "object.h"
#include "scope.h"

static inline bool object_sameRegister(const Object *a, const Object *b)
{
    return a->type == OBJECT_TYPE_REGISTER && b->type == OBJECT_TYPE_REGISTER &&
           a->value.symbol->index == b->value.symbol->index;
}

static inline bool isExpressionOperationLegal(const ExpOp eop, const ObjectType targetType)
{
    if (ExpOp_isArithmetic(eop) && !ObjectType_isNumber(targetType))
    {
        if (eop == OP_ADD && targetType == OBJECT_TYPE_STR)
        {
            // String concatenation is legal
        }
        else
        {
            yyerrorf("運算符號『%s』不適用於『%s』之屬\n", expOp2str[eop], objectType2str[targetType]);
            return false;
        }
    }
    if (ExpOp_isBooleanOnly(eop) && targetType != OBJECT_TYPE_BOOL)
    {
        yyerrorf("運算符號『%s』不適用於『%s』之屬\n", expOp2str[eop], objectType2str[targetType]);
        return false;
    }
    if (eop == OP_MOD && !ObjectType_isInteger(targetType))
    {
        yyerrorf("運算符號『%s』不適用於『%s』之屬\n", expOp2str[eop], objectType2str[targetType]);
        return false;
    }
    return true;
}

Object code_expression(const ExpOp eop, const bool opLeft, Object *a, Object *b,
                       const YYLTYPE *aLoc, const YYLTYPE *bLoc)
{
    ObjectType aValueType = object_getValueType(a), bValueType = object_getValueType(b);

    const ObjectType targetType = object_getPromotedType(aValueType, bValueType);

    // TODO: 實作二元運算式 IR 生成，完成後回傳 OBJECT_TYPE_REGISTER Object
    //   1. 分配結果暫存器（型別視運算子是否輸出布林而定）
    // var: changeable reg: load, result of calculation
    const SymbolData resultReg = ExpOp_isOutputLogic(eop) ? object_createRegisterSymbol(OBJECT_TYPE_BOOL) : object_createRegisterSymbol(targetType);
    //   2. 驗證運算子與型別合法（isExpressionOperationLegal）
    if (!isExpressionOperationLegal(eop, targetType))
        goto FAILED;
    //   3. 取得兩側運算元字串，注意 opLeft 決定 a/b 的左右方向
    char aName[MAX_NAME_LENGTH], bName[MAX_NAME_LENGTH];
    Object regA = object_loadRegAndPromote(a, targetType, aName, MAX_NAME_LENGTH);
    Object regB = object_loadRegAndPromote(b, targetType, bName, MAX_NAME_LENGTH);
    if (regA.type == OBJECT_TYPE_UNDEFINED || regB.type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;
    //   4. 根據型別（整數/浮點）選擇對應的 IR opcode（opIRIntNames / opIRFloatNames）
    const char *opType = ObjectType_isFloat(targetType)
                             ? opIRFloatNames[eop]
                             : opIRIntNames[eop];
    //   5. 輸出 IR 指令；字串加法需呼叫 runtime 函式而非算術指令
    const char *lhs = opLeft ? aName : bName;
    const char *rhs = opLeft ? bName : aName;
    buffPrintln(&ctx->code, "%%reg%s = %s %s %s, %s",
                resultReg.name, opType, objectType2llvmType[targetType], lhs, rhs);
    //   6. 清理 Object，回傳 REGISTER Object
    if (a->type == OBJECT_TYPE_SYMBOL)
        object_free(&regA);
    if (b->type == OBJECT_TYPE_SYMBOL)
        object_free(&regB);
    if (!object_sameRegister(a, b))
        object_free(a);
    object_free(b);
    return (Object){OBJECT_TYPE_REGISTER, .capturedIndex = -1, .value.symbol = cloneStruct(SymbolData, &resultReg)};

FAILED:
    if (!object_sameRegister(a, b))
        object_free(a);
    object_free(b);
    return (Object){.type = OBJECT_TYPE_UNDEFINED, .value = {}};
}

Object code_expressionMod(ExpOp dop, ExpOp eop, bool op_left, Object *a, Object *b,
                          YYLTYPE *dopLoc, YYLTYPE *eopLoc)
{
    if (dop != OP_DIV)
    {
        yyerrorf("欲問所餘，必先用除\n");
        goto FAILED;
    }
    return code_expression(eop, op_left, a, b, dopLoc, eopLoc);

FAILED:
    if (!object_sameRegister(a, b))
        object_free(a);
    object_free(b);
    return (Object){.type = OBJECT_TYPE_UNDEFINED, .value = {}};
}

Object code_expressionChain(ExpOp eop, bool op_left, Object *a, Object *b,
                            YYLTYPE *aLoc, YYLTYPE *bLoc)
{
    return code_expression(eop, op_left, a, b, aLoc, bLoc);
}

Object code_expressionChainMod(ExpOp dop, ExpOp eop, bool op_left, Object *a, Object *b,
                               YYLTYPE *dopLoc, YYLTYPE *eopLoc)
{
    if (dop != OP_DIV)
    {
        yyerrorf("欲問所餘，必先用除\n");
        object_free(a);
        object_free(b);
        return (Object){.type = OBJECT_TYPE_UNDEFINED, .value = {}};
    }
    return code_expressionChain(eop, op_left, a, b, dopLoc, eopLoc);
}
