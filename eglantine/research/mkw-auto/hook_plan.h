#ifndef SDS_MKW_HOOK_PLAN_H
#define SDS_MKW_HOOK_PLAN_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum {
    MKW_HOOK_COUNT = 16,
    MKW_HOOK_STUB_STRIDE = 16,
    MKW_HOOK_SVC_BASE = 0x9000,
};

typedef struct {
    uint32_t slot_offset;
    uint32_t original_offset;
    uint32_t stub_offset;
    uint32_t instructions[4];
} MkwHook;

typedef struct {
    MkwHook hooks[MKW_HOOK_COUNT];
} MkwHookPlan;

// Computes thunks only. The caller must supply slots confirmed by DT_RELR,
// verify the selected build and text padding, and install the game callback
// before placing these thunks in executable memory.
bool mkw_make_hook_plan(uint32_t text_start, uint32_t text_end,
                        uint32_t padding_end, const uint32_t slots[MKW_HOOK_COUNT],
                        const uint32_t targets[MKW_HOOK_COUNT], MkwHookPlan *output);

// The JIT supplies the issuing instruction's PC, not the resumed PC.
bool mkw_match_hook(const MkwHookPlan *plan, uint64_t module_base,
                    uint64_t svc_instruction_pc, uint32_t svc, size_t *index);

#endif
