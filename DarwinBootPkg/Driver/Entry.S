// SPDX-License-Identifier: BSD-2-Clause-Patent
#include <AsmMacroLib.h>

ASM_FUNC(DarwinCurrentEl)
  mrs x0, CurrentEL
  ret

// x0=PA, x1=size: write back and drop the data cache lines of a mapped range.
ASM_FUNC(DarwinFlush)
  cbz x1, 2f
  add x1, x0, x1
  mrs x2, ctr_el0
  ubfx x2, x2, #16, #4
  mov x3, #4
  lsl x2, x3, x2
  sub x3, x2, #1
  bic x0, x0, x3
1:
  dc civac, x0
  add x0, x0, x2
  cmp x0, x1
  b.lo 1b
  dsb sy
2:
  ret

// x0=boot_args PA, x1=entry PA, x2=owned PA, x3=owned size, x4=frame buffer
// PA (0 for none), x5=its size in bytes. EL1 or EL2 (drops to EL1h).
ASM_FUNC(DarwinEnter)
  msr daifset, #15
  mrs x6, ctr_el0
  ubfx x6, x6, #16, #4
  mov x7, #4
  lsl x6, x7, x6
  sub x7, x6, #1
  // Paint and flush a 24x24 green square (BGRA 0xFF00FF00) in the bottom-right
  // corner (slot 0 of 3: x=width-120, y=height-48; 12px gap, 24px edge margin)
  // before cache maintenance, MMU shutdown and the branch to the kernel.
  cbz x4, 2f
  ldr x9, [x0, #0x38]
  cbz x9, 2f
  ldr x10, [x0, #0x40]
  ldr x11, [x0, #0x48]
  subs x10, x10, #120
  b.lo 2f
  subs x11, x11, #48
  b.lo 2f
  madd x11, x11, x9, x4
  add x11, x11, x10, lsl #2
  mov w12, #0xFF00
  movk w12, #0xFF00, lsl #16
  mov x10, #24
3:
  mov x13, #96
4:
  subs x13, x13, #4
  str w12, [x11, x13]
  b.ne 4b
  dsb sy
  bic x14, x11, x7
  add x15, x11, #96
5:
  dc civac, x14
  add x14, x14, x6
  cmp x14, x15
  b.lo 5b
  add x11, x11, x9
  subs x10, x10, #1
  b.ne 3b
  dsb sy
2:
  add x5, x2, x3
  bic x4, x2, x7
  dsb sy
1:
  dc civac, x4
  add x4, x4, x6
  cmp x4, x5
  b.lo 1b
  dsb sy
  // Clean DarwinEnter's own code lines to PoC before disabling MMU/caches.
  adr x4, DarwinEnter
  bic x4, x4, x7
  add x5, x4, #512
7:
  dc civac, x4
  add x4, x4, x6
  cmp x4, x5
  b.lo 7b
  dsb sy
  ic iallu
  dsb sy
  isb
  mrs x4, CurrentEL
  cmp x4, #8
  b.eq Ldrop_el2
  mrs x4, sctlr_el1
  bic x4, x4, #1
  bic x4, x4, #4
  bic x4, x4, #0x1000
  msr sctlr_el1, x4
  isb
  tlbi vmalle1
  dsb sy
  isb
  br x1

Ldrop_el2:
  mrs x4, sctlr_el2
  bic x4, x4, #1
  bic x4, x4, #4
  bic x4, x4, #0x1000
  msr sctlr_el2, x4
  isb
  mov x4, #(1 << 31)              // HCR_EL2.RW (AArch64 EL1)
  mov x5, #((1 << 8) | (1 << 9))  // HCR_EL2.APK (bit 40) | API (bit 41)
  orr x4, x4, x5, lsl #32
  msr hcr_el2, x4
  isb
  mov x4, #0x33ff                 // CPTR_EL2: RES1 bits, TFP=0 (no FP/SIMD traps)
  msr cptr_el2, x4
  msr hstr_el2, xzr
  mov x4, #3                      // CNTHCTL_EL2: EL1PCTEN | EL1PCEN
  msr cnthctl_el2, x4
  msr cntvoff_el2, xzr
  mrs x4, midr_el1
  msr vpidr_el2, x4
  mrs x4, mpidr_el1
  msr vmpidr_el2, x4
  mrs x4, id_aa64pfr0_el1
  ubfx x4, x4, #24, #4
  cbz x4, 6f
  mov x4, #0xf
  msr S3_4_C12_C9_5, x4           // ICC_SRE_EL2 = SRE | DFB | DIB | Enable
  isb
  msr S3_4_C12_C11_0, xzr         // ICH_HCR_EL2 = 0
6:
  mrs x4, sctlr_el1
  bic x4, x4, #1                  // M = 0
  bic x4, x4, #2                  // A = 0
  bic x4, x4, #4                  // C = 0
  bic x4, x4, #0x1000             // I = 0
  bic x4, x4, #(1 << 19)          // WXN = 0
  bic x4, x4, #((1 << 24) | (1 << 25)) // E0E = 0, EE = 0
  msr sctlr_el1, x4
  isb
  tlbi alle2
  tlbi vmalle1
  dsb sy
  isb
  mov x4, #0x3c5                  // DAIF masked, EL1h
  msr spsr_el2, x4
  msr elr_el2, x1
  dsb sy
  isb
  eret
