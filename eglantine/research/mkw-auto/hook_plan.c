#include "hook_plan.h"

bool mkw_make_hook_plan(uint32_t text_start, uint32_t text_end,
                        uint32_t padding_end, const uint32_t slots[MKW_HOOK_COUNT],
                        const uint32_t targets[MKW_HOOK_COUNT], MkwHookPlan *output) {
    if (!slots || !targets || !output || text_start >= text_end) {
        return false;
    }

    const uint64_t first_stub = ((uint64_t)text_end + MKW_HOOK_STUB_STRIDE - 1) &
                                ~(uint64_t)(MKW_HOOK_STUB_STRIDE - 1);
    if (first_stub + MKW_HOOK_COUNT * MKW_HOOK_STUB_STRIDE > padding_end) {
        return false;
    }

    MkwHookPlan candidate;
    for (size_t i = 0; i < MKW_HOOK_COUNT; ++i) {
        const uint32_t target = targets[i];
        const uint32_t slot = slots[i];
        if ((slot & 7) || slot < padding_end || (target & 3) ||
            target < text_start || target >= text_end) {
            return false;
        }
        for (size_t previous = 0; previous < i; ++previous) {
            if (slots[previous] == slot) {
                return false;
            }
        }

        const uint32_t stub = (uint32_t)(first_stub + i * MKW_HOOK_STUB_STRIDE);
        // Each vtable caller keeps its original LR. The SVC callback is
        // responsible for preserving the guest input registers.
        const int64_t branch_distance = (int64_t)target - ((int64_t)stub + 8);
        if (branch_distance < -(INT64_C(1) << 27) || branch_distance >= (INT64_C(1) << 27)) {
            return false;
        }
        candidate.hooks[i] = (MkwHook){
            .slot_offset = slot,
            .original_offset = target,
            .stub_offset = stub,
            .instructions = {
                UINT32_C(0xd503245f),  // BTI c
                UINT32_C(0xd4000001) | ((MKW_HOOK_SVC_BASE + (uint32_t)i) << 5),
                UINT32_C(0x14000000) | ((uint32_t)(branch_distance / 4) & UINT32_C(0x03ffffff)),
                UINT32_C(0xd503201f),  // NOP
            },
        };
    }
    *output = candidate;
    return true;
}

bool mkw_match_hook(const MkwHookPlan *plan, uint64_t module_base,
                    uint64_t svc_instruction_pc, uint32_t svc, size_t *index) {
    if (!plan || !index || svc < MKW_HOOK_SVC_BASE || svc_instruction_pc < module_base) {
        return false;
    }
    const size_t id = svc - MKW_HOOK_SVC_BASE;
    if (id >= MKW_HOOK_COUNT ||
        svc_instruction_pc - module_base != (uint64_t)plan->hooks[id].stub_offset + 4) {
        return false;
    }
    *index = id;
    return true;
}
