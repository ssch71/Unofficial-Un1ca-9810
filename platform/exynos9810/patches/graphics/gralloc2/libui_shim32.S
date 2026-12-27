// 32-bit counterpart of libui_shim.S, for the Android 16 libui.so in system/lib.
// Build: clang --target=armv7a-linux-androideabi31 -nostdlib -shared -fuse-ld=lld \
//          -Wl,-soname,libui_shim.so -Wl,-z,max-page-size=4096 -o libui_shim.so libui_shim32.S

    .syntax unified
    .arch armv7-a
    .thumb
    .text

// status_t GraphicBufferMapper::getSmpte2094_50(const native_handle_t*, std::optional<std::vector<uint8_t>>*)
    .globl _ZN7android19GraphicBufferMapper15getSmpte2094_50EPK13native_handlePNSt3__18optionalINS4_6vectorIhNS4_9allocatorIhEEEEEE
    .type  _ZN7android19GraphicBufferMapper15getSmpte2094_50EPK13native_handlePNSt3__18optionalINS4_6vectorIhNS4_9allocatorIhEEEEEE, %function
// status_t GraphicBufferMapper::setSmpte2094_50(const native_handle_t*, std::optional<std::vector<uint8_t>>)
    .globl _ZN7android19GraphicBufferMapper15setSmpte2094_50EPK13native_handleNSt3__18optionalINS4_6vectorIhNS4_9allocatorIhEEEEEE
    .type  _ZN7android19GraphicBufferMapper15setSmpte2094_50EPK13native_handleNSt3__18optionalINS4_6vectorIhNS4_9allocatorIhEEEEEE, %function
// status_t GraphicBuffer::getSmpte2094_50(std::optional<std::vector<uint8_t>>*) const
    .globl _ZNK7android13GraphicBuffer15getSmpte2094_50EPNSt3__18optionalINS1_6vectorIhNS1_9allocatorIhEEEEEE
    .type  _ZNK7android13GraphicBuffer15getSmpte2094_50EPNSt3__18optionalINS1_6vectorIhNS1_9allocatorIhEEEEEE, %function
    .p2align 2
_ZN7android19GraphicBufferMapper15getSmpte2094_50EPK13native_handlePNSt3__18optionalINS4_6vectorIhNS4_9allocatorIhEEEEEE:
_ZN7android19GraphicBufferMapper15setSmpte2094_50EPK13native_handleNSt3__18optionalINS4_6vectorIhNS4_9allocatorIhEEEEEE:
_ZNK7android13GraphicBuffer15getSmpte2094_50EPNSt3__18optionalINS1_6vectorIhNS1_9allocatorIhEEEEEE:
    mvn  r0, #37                // INVALID_OPERATION (-38)
    bx   lr

// std::string decodeGrallocUsage(uint64_t): returns an empty libc++ short string via r0
    .globl _Z18decodeGrallocUsagey
    .type  _Z18decodeGrallocUsagey, %function
    .p2align 2
_Z18decodeGrallocUsagey:
    movs r1, #0
    strd r1, r1, [r0]
    str  r1, [r0, #8]
    bx   lr

// bool FenceTime::wasPendingAt(nsecs_t): this Android 16 build predates it.
// Same as the 64-bit libui: getSignalTime() >= time (a pending fence reports INT64_MAX)
    .globl _ZN7android9FenceTime12wasPendingAtEx
    .type  _ZN7android9FenceTime12wasPendingAtEx, %function
    .p2align 2
_ZN7android9FenceTime12wasPendingAtEx:
    push {r4, r5, r7, lr}
    mov  r4, r2
    mov  r5, r3
    bl   _ZN7android9FenceTime13getSignalTimeEv
    subs r0, r0, r4
    sbcs r1, r1, r5
    ite  ge
    movge r0, #1
    movlt r0, #0
    pop  {r4, r5, r7, pc}

    .section .note.GNU-stack,"",%progbits
