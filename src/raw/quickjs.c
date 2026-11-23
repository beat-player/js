#include "quickjs.h"
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define QJS_SHIM_API __declspec(dllexport)
#else
#define QJS_SHIM_API __attribute__((visibility("default")))
#endif

typedef struct qjs_ctx {
    JSRuntime *rt;
    JSContext *ctx;
} qjs_ctx;

/* Copy a C string of known length into a malloc'd, NUL-terminated buffer. */
static char *copy_cstring(const char *s, size_t len, size_t *out_len) {
    char *buf = malloc(len + 1);
    if (!buf) return NULL;
    memcpy(buf, s, len);
    buf[len] = '\0';
    *out_len = len;
    return buf;
}

/* Consume the pending exception and describe it as "<String(exc)>" plus, for
   an object with a string `stack` property, "\n<stack>". */
static char *take_exception(JSContext *ctx, size_t *out_len) {
    JSValue exc = JS_GetException(ctx);
    JSValue stack_value = JS_UNDEFINED;
    const char *message = NULL;
    const char *stack = NULL;
    size_t message_len = 0;
    size_t stack_len = 0;
    size_t total = 0;
    size_t offset = 0;
    int owned_message = 1;
    char *buf = NULL;

    message = JS_ToCStringLen(ctx, &message_len, exc);
    if (!message) {
        /* ToString on the exception itself failed; drop that error too. */
        JS_FreeValue(ctx, JS_GetException(ctx));
        message = "Error";
        message_len = 5;
        owned_message = 0;
    }

    if (JS_IsObject(exc)) {
        stack_value = JS_GetPropertyStr(ctx, exc, "stack");
        if (JS_IsException(stack_value)) {
            JS_FreeValue(ctx, JS_GetException(ctx));
            stack_value = JS_UNDEFINED;
        } else if (JS_IsString(stack_value)) {
            stack = JS_ToCStringLen(ctx, &stack_len, stack_value);
            if (!stack) JS_FreeValue(ctx, JS_GetException(ctx));
        }
    }

    total = message_len + (stack ? 1 + stack_len : 0);
    buf = malloc(total + 1);
    if (buf) {
        memcpy(buf, message, message_len);
        offset = message_len;
        if (stack) {
            buf[offset++] = '\n';
            memcpy(buf + offset, stack, stack_len);
            offset += stack_len;
        }
        buf[offset] = '\0';
        *out_len = offset;
    }

    if (stack) JS_FreeCString(ctx, stack);
    if (owned_message) JS_FreeCString(ctx, message);
    JS_FreeValue(ctx, stack_value);
    JS_FreeValue(ctx, exc);
    return buf;
}

/* memory_limit/stack_size: 0 keeps QuickJS defaults. NULL on failure. */
QJS_SHIM_API qjs_ctx *qjs_new(size_t memory_limit, size_t stack_size) {
    qjs_ctx *c = (qjs_ctx *)calloc(1, sizeof(qjs_ctx));
    if (!c) return NULL;

    c->rt = JS_NewRuntime();
    if (!c->rt) {
        free(c);
        return NULL;
    }
    if (memory_limit > 0) JS_SetMemoryLimit(c->rt, memory_limit);
    if (stack_size > 0) JS_SetMaxStackSize(c->rt, stack_size);

    c->ctx = JS_NewContext(c->rt);
    if (!c->ctx) {
        JS_FreeRuntime(c->rt);
        free(c);
        return NULL;
    }
    return c;
}

/* Global script eval followed by all pending promise jobs. The result is the
   script's completion value as String(value). Errors carry "<message>\n<stack>". */
QJS_SHIM_API char *qjs_eval(qjs_ctx *c, const char *code, size_t len,
                            const char *filename, size_t *out_len, int *is_error) {
    JSContext *ctx;
    JSContext *job_ctx = NULL;
    JSValue result;
    const char *str;
    size_t str_len = 0;
    int status;
    char *out;

    if (!c || !c->ctx || !code || !out_len || !is_error) return NULL;
    *out_len = 0;
    *is_error = 0;
    ctx = c->ctx;

    result = JS_Eval(ctx, code, len, filename ? filename : "<eval>",
                     JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(result)) {
        JS_FreeValue(ctx, result);
        *is_error = 1;
        return take_exception(ctx, out_len);
    }

    do {
        status = JS_ExecutePendingJob(c->rt, &job_ctx);
    } while (status > 0);

    if (status < 0) {
        JS_FreeValue(ctx, result);
        *is_error = 1;
        return take_exception(job_ctx ? job_ctx : ctx, out_len);
    }

    str = JS_ToCStringLen(ctx, &str_len, result);
    if (!str) {
        JS_FreeValue(ctx, result);
        *is_error = 1;
        return take_exception(ctx, out_len);
    }
    out = copy_cstring(str, str_len, out_len);
    JS_FreeCString(ctx, str);
    JS_FreeValue(ctx, result);
    return out;
}

QJS_SHIM_API void qjs_free_string(char *s) {
    free(s);
}

QJS_SHIM_API void qjs_free(qjs_ctx *c) {
    if (!c) return;
    if (c->ctx) JS_FreeContext(c->ctx);
    if (c->rt) JS_FreeRuntime(c->rt);
    free(c);
}
