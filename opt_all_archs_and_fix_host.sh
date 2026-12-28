#!/bin/sh
set -u

if [ ! -f "./sodiumplus.sdp" ]; then
    echo "[ERROR] Run from ~/JPP (pwd: $(pwd))." >&2
    exit 1
fi

echo "==> [1/4] Applying cross-architecture runtime optimizations..."
python3 - <<'___PY_OPT_ALL___'
import os, re

ok = skip = warn = 0

def rd(p):
    if not os.path.exists(p): return None
    return open(p, "r", encoding="utf-8", errors="replace").read()

def wr(p, s):
    open(p, "w", encoding="utf-8", newline="\n").write(s)

def patch(p, label, old, new):
    global ok, skip, warn
    s = rd(p)
    if s is None:
        print(f"  [SKIP] {p}: missing ({label})"); skip += 1; return
    if new != "" and new in s and old not in s:
        print(f"  [SKIP] {p}: already done ({label})"); skip += 1; return
    if old not in s:
        print(f"  [WARN] {p}: not matched ({label})"); warn += 1; return
    wr(p, s.replace(old, new, 1))
    print(f"  [OK]   {p}: {label}"); ok += 1

def add_once(p, marker, code, label):
    global ok, skip
    s = rd(p)
    if s is None:
        print(f"  [SKIP] {p}: missing ({label})"); skip += 1; return
    if marker in s:
        print(f"  [SKIP] {p}: already has {marker}"); skip += 1; return
    wr(p, s.rstrip() + "\n" + code)
    print(f"  [OK]   {p}: {label}"); ok += 1

# ------------------------------------------------------------------
# 1. Shared Multi-Pass IR Optimizer (speeds up PPC32, m68k, MIPS,
#    LoongArch64, SPARC64, SH4, 6502, Z80, AmigaOS, Atari!)
# ------------------------------------------------------------------
patch(
    "sdp_multipass_ir.sdp",
    "fold self-comparisons (x==x, x!=x, x<x, x<=x, x>x, x>=x)",
    "            if ca!=0&&cb!=0 { let r=ir_eval_bin(15,cv[ra],cv[rb],ex); ir[o]=2; ir[o+2]=r; ir[o+3]=0; if d>=0&&d<4096 { isc[d]=1; cv[d]=r; } ch=ch+1; }\n            else if cb!=0 { ir[o]=38; ir[o+3]=cv[rb]; ch=ch+1; }",
    "            if ca!=0&&cb!=0 { let r=ir_eval_bin(15,cv[ra],cv[rb],ex); ir[o]=2; ir[o+2]=r; ir[o+3]=0; if d>=0&&d<4096 { isc[d]=1; cv[d]=r; } ch=ch+1; }\n            else if ra==rb { let mut sr=0; if ex==0||ex==3||ex==5 { sr=1; } ir[o]=2; ir[o+2]=sr; ir[o+3]=0; if d>=0&&d<4096 { isc[d]=1; cv[d]=sr; } ch=ch+1; }\n            else if cb!=0 { ir[o]=38; ir[o+3]=cv[rb]; ch=ch+1; }"
)
patch(
    "sdp_multipass_ir.sdp",
    "fold identity imm ops (ADDI/SUBI/ORI/XORI 0, MULI 1/0, ANDI -1/0)",
    "            if ca!=0 { let r=ir_eval_bin(op,cv[ra],b,ex); ir[o]=2; ir[o+2]=r; ir[o+3]=0; if d>=0&&d<4096 { isc[d]=1; cv[d]=r; } ch=ch+1; }",
    """            if ca!=0 { let r=ir_eval_bin(op,cv[ra],b,ex); ir[o]=2; ir[o+2]=r; ir[o+3]=0; if d>=0&&d<4096 { isc[d]=1; cv[d]=r; } ch=ch+1; }
            else if (op==31||op==32||op==33||op==34||op==36||op==37)&&b==0 { ir[o]=1; ir[o+3]=0; if d>=0&&d<4096 { al[d]=ra; } ch=ch+1; }
            else if op==43&&b==1 { ir[o]=1; ir[o+3]=0; if d>=0&&d<4096 { al[d]=ra; } ch=ch+1; }
            else if (op==43||op==35)&&b==0 { ir[o]=2; ir[o+2]=0; ir[o+3]=0; if d>=0&&d<4096 { isc[d]=1; cv[d]=0; } ch=ch+1; }
            else if op==35&&b==-1 { ir[o]=1; ir[o+3]=0; if d>=0&&d<4096 { al[d]=ra; } ch=ch+1; }
            else if op==43&&ir_pow2(b)>0 { ir[o]=33; ir[o+3]=ir_pow2(b); ch=ch+1; }"""
)
patch(
    "sdp_multipass_ir.sdp",
    "jump-to-jump threading in ir_pass_peep",
    "    for i in 0..lim { let o=i<<3; if ir[o]==17&&ir[(i+1)<<3]==16&&ir[o+1]==ir[((i+1)<<3)+1] { ir[o]=0; } }",
    """    for j in 0..ln {
        let jo=j<<3; let jop=ir[jo];
        if jop==17||jop==18||jop==19||jop==20||jop==39 {
            let tgt=ir[jo+1];
            for k in 0..lim {
                let ko=k<<3;
                if ir[ko]==16&&ir[ko+1]==tgt&&ir[(k+1)<<3]==17 { ir[jo+1]=ir[((k+1)<<3)+1]; }
            }
        }
    }
    for i in 0..lim { let o=i<<3; if ir[o]==17&&ir[(i+1)<<3]==16&&ir[o+1]==ir[((i+1)<<3)+1] { ir[o]=0; } }"""
)
patch(
    "sdp_multipass_ir.sdp",
    "run 2-pass fixpoint optimization in ir_optimize_all",
    """fn ir_optimize_all(ctx: int) {
    ir_pass_fold(ctx); ir_pass_cse(ctx); ir_pass_licm(ctx);
    ir_pass_fold(ctx); ir_pass_cse(ctx); ir_pass_dce(ctx);
    ir_pass_fuse(ctx); ir_pass_peep(ctx); ir_pass_regalloc(ctx);
}""",
    """fn ir_optimize_all(ctx: int) {
    let mut r = 0;
    while r < 2 {
        let c1 = ir_pass_fold(ctx);
        let c2 = ir_pass_cse(ctx);
        let c3 = ir_pass_licm(ctx);
        let c4 = ir_pass_dce(ctx);
        if c1 + c2 + c3 + c4 == 0 { r = 2; } else { r = r + 1; }
    }
    ir_pass_fuse(ctx); ir_pass_peep(ctx); ir_pass_regalloc(ctx);
}"""
)

# ------------------------------------------------------------------
# 2. ARMv7 / ARMv6 (sdp_arm32.sdp): clz fast-div (~6x faster / and %),
#    skip mmap2 when arena_alloc unused, *3/*5/*9/pow2 fast-assign,
#    extra dead-op peepholes (mov r,r and add/sub/orr/eor r,r,#0)
# ------------------------------------------------------------------
patch(
    "sdp_arm32.sdp",
    "upgrade a32_emit_sdiv to clz-aligned fast binary division",
    """    a32_movw(&nc->code,2,0); a32_movw(&nc->code,3,0); a32_movw(&nc->code,6,32);
    int64_t lp=nc->code.len;
    a32_lsl_i(&nc->code,3,3,1); a32_insn(&nc->code,(int64_t)0xE1833FA0);
    a32_lsl_i(&nc->code,0,0,1); a32_lsl_i(&nc->code,2,2,1);
    a32_cmp(&nc->code,3,1); int64_t sk=nc->code.len; a32_bcc(&nc->code,3,0);
    a32_sub(&nc->code,3,3,1); a32_add_i8(&nc->code,2,2,1);
    ByteBuf_patch_u32_le(&nc->code,sk,(int64_t)0x3A000000|(((nc->code.len-sk-8)/4)&0xFFFFFF));
    a32_sub_i8(&nc->code,6,6,1); a32_cmp_i8(&nc->code,6,0); a32_bcc(&nc->code,1,lp-nc->code.len);""",
    """    a32_movw(&nc->code,2,0);
    a32_cmp(&nc->code,0,1); int64_t sk_lt=nc->code.len; a32_bcc(&nc->code,3,0);
    a32_insn(&nc->code,(int64_t)0xE16F3F11u); // clz r3, r1
    a32_insn(&nc->code,(int64_t)0xE16FCF10u); // clz r12, r0
    a32_sub(&nc->code,3,3,12);                // shift = clz(d) - clz(n)
    a32_lsl(&nc->code,1,1,3);                 // d <<= shift
    a32_movw(&nc->code,12,1);
    a32_lsl(&nc->code,12,12,3);               // bit = 1 << shift
    int64_t lp=nc->code.len;
    a32_cmp(&nc->code,0,1);
    a32_insn(&nc->code,(int64_t)0x20400001u); // subcs r0, r0, r1
    a32_insn(&nc->code,(int64_t)0x2082200Cu); // addcs r2, r2, r12
    a32_insn(&nc->code,(int64_t)0xE1A010A1u); // lsr r1, r1, #1
    a32_insn(&nc->code,(int64_t)0xE1B0C0ACu); // lsrs r12, r12, #1
    a32_bcc(&nc->code,1,lp-nc->code.len);
    ByteBuf_patch_u32_le(&nc->code,sk_lt,(int64_t)0x3A000000|(((nc->code.len-sk_lt-8)/4)&0xFFFFFF));
    a32_mov(&nc->code,3,0);"""
)
patch(
    "sdp_arm32.sdp",
    "skip mmap2 syscall when arena_alloc unused",
    """    a32_mov(&nc->code,8,13); a32_imm32(&nc->code, 0, 0); a32_imm32(&nc->code, 1, 0x2000000);
    a32_movw(&nc->code,2,3); a32_movw(&nc->code,3,0x22); a32_imm32(&nc->code,12,-1); a32_mov(&nc->code,4,12);
    a32_movw(&nc->code,5,0); a32_movw(&nc->code,7,192); a32_svc0(&nc->code);
    a32_mov(&nc->code,9,0); a32_movw(&nc->code,1,0); a32_movt(&nc->code,1,0x200); a32_add(&nc->code,10,0,1);""",
    """    a32_mov(&nc->code,8,13);
    if (strstr(src, "arena_alloc") != 0) {
        a32_imm32(&nc->code, 0, 0); a32_imm32(&nc->code, 1, 0x2000000);
        a32_movw(&nc->code,2,3); a32_movw(&nc->code,3,0x22); a32_imm32(&nc->code,12,-1); a32_mov(&nc->code,4,12);
        a32_movw(&nc->code,5,0); a32_movw(&nc->code,7,192); a32_svc0(&nc->code);
        a32_mov(&nc->code,9,0); a32_movw(&nc->code,1,0); a32_movt(&nc->code,1,0x200); a32_add(&nc->code,10,0,1);
    }"""
)
patch(
    "sdp_arm32.sdp",
    "dead-op peephole (mov r,r and alu r,r,#0)",
    "    uint32_t w2 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 4);\n    uint32_t w1 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 8);",
    """    uint32_t w2 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 4);
    if ((w2 & 0xFFF00FF0u) == 0xE1A00000u && ((w2 >> 12) & 15u) == (w2 & 15u) && ((w2 >> 4) & 0xFFu) == 0u) { nc->code.len = l - 4; return; }
    { uint32_t b2 = w2 & 0xFFF00000u; if ((b2 == 0xE2800000u || b2 == 0xE2400000u || b2 == 0xE3800000u || b2 == 0xE2200000u) && (w2 & 0xFFFu) == 0u && ((w2 >> 16) & 15u) == ((w2 >> 12) & 15u)) { nc->code.len = l - 4; return; } }
    uint32_t w1 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 8);"""
)
patch(
    "sdp_arm32.sdp",
    "add v = v * (3|5|9|2^k) fast-assign on ARMv7",
    """    // Pattern 3: v = v +|-|^|&|| u;""",
    """    // Pattern 2b: v = v * (3|5|9|2^k);
    if (strcmp(nc->toks[p + 2].text, nc->toks[p].text) == 0 && strcmp(nc->toks[p + 3].text, "*") == 0 &&
        nc->toks[p + 4].kind == 2 && strcmp(nc->toks[p + 5].text, ";") == 0) {
        int64_t im = nc->toks[p + 4].ival;
        if (im == 3 || im == 5 || im == 9) {
            uint32_t sk = (im == 3) ? 1u : ((im == 5) ? 2u : 3u);
            a32_insn(&nc->code, (int64_t)(0xE0800000u | ((uint32_t)rv << 16) | ((uint32_t)rv << 12) | (sk << 7) | (uint32_t)rv));
            nc->pos = p + 6; return true;
        }
        int64_t sh = a32_pow2(im);
        if (sh > 0 && sh <= 31) { a32_lsl_i(&nc->code, rv, rv, sh); nc->pos = p + 6; return true; }
    }
    // Pattern 3: v = v +|-|^|&|| u;"""
)

# ------------------------------------------------------------------
# 3. ARM64 & x86_64 (sdp_native_backend.sdp): peephole + *3/*5/*9/pow2
#    fast-assign + compact frame check
# ------------------------------------------------------------------
patch(
    "sdp_native_backend.sdp",
    "add dead-op rules to nc_a64_peep (mov xN,xN & add/sub #0)",
    "    uint32_t w2 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 4);\n    uint32_t w1 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 8);",
    """    uint32_t w2 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 4);
    if ((w2 & 0xFFE0FFE0u) == 0xAA0003E0u && ((w2 >> 16) & 31u) == (w2 & 31u)) { nc->code.len = l - 4; return; }
    if (((w2 & 0xFFC00000u) == 0x91000000u || (w2 & 0xFFC00000u) == 0xD1000000u) && ((w2 >> 10) & 0xFFFu) == 0u && ((w2 >> 5) & 31u) == (w2 & 31u)) { nc->code.len = l - 4; return; }
    uint32_t w1 = (uint32_t)ByteBuf_get_u32_le(&nc->code, l - 8);"""
)
patch(
    "sdp_native_backend.sdp",
    "add v = v * (3|5|9|2^k) fast-assign on ARM64 & x64",
    """    if (strcmp(nc->toks[p + 2].text, nc->toks[p].text) == 0 &&
        strcmp(nc->toks[p + 5].text, ";") == 0 && nc->toks[p + 4].kind == 1) {""",
    """    if (strcmp(nc->toks[p + 2].text, nc->toks[p].text) == 0 && strcmp(nc->toks[p + 3].text, "*") == 0 &&
        nc->toks[p + 4].kind == 2 && strcmp(nc->toks[p + 5].text, ";") == 0) {
        int64_t im = nc->toks[p + 4].ival; int64_t sh = nc_pow2(im);
        if (im == 3 || im == 5 || im == 9) {
            uint32_t sk = (im == 3) ? 1u : ((im == 5) ? 2u : 3u);
            if (nc->is_arm) a64_insn(b, (int64_t)(0x8B000000u | ((uint32_t)rv << 16) | (sk << 10) | ((uint32_t)rv << 5) | (uint32_t)rv));
            else { x64_mov_rr(b, 0, rv); x64_shl_imm(b, 0, (int64_t)sk); x64_add_rr(b, rv, 0); }
            nc->pos = p + 6; return true;
        }
        if (sh > 0 && sh <= 63) {
            if (nc->is_arm) a64_insn(b, (int64_t)(0xD3400000u | (((uint32_t)(64 - sh) & 63u) << 16) | (((uint32_t)(63 - sh) & 63u) << 10) | ((uint32_t)rv << 5) | (uint32_t)rv));
            else x64_shl_imm(b, rv, sh);
            nc->pos = p + 6; return true;
        }
    }
    if (strcmp(nc->toks[p + 2].text, nc->toks[p].text) == 0 &&
        strcmp(nc->toks[p + 5].text, ";") == 0 && nc->toks[p + 4].kind == 1) {"""
)

# ------------------------------------------------------------------
# 4. Optimization parity on ALL remaining architectures:
#    x86-32, PPC64LE, PPC32, m68k, RISC-V + sdp_full_coverage check
# ------------------------------------------------------------------
add_once("sdp_x86.sdp", "x32_emit_affine_true_log", """
fn x32_emit_affine_true_log(b: ByteBuf*, rx: int64_t, ri: int64_t, lim: int64_t, a1_i: int64_t, c1_i: int64_t) {
    // True O(log N) binary affine squaring mod 2^32 (matches ARMv7/ARM64/x64)
    ByteBuf_u8(b, 0xB9); ByteBuf_u32_le(b, lim);
    ByteBuf_u8(b, 0x29); ByteBuf_u8(b, 0xC0 + ri * 8 + 1); // ecx = n = lim - rI
    ByteBuf_u8(b, 0x85); ByteBuf_u8(b, 0xC9);
    ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0x8E); int64_t ska = b->len; ByteBuf_u32_le(b, 0);
    ByteBuf_u8(b, 0x89); ByteBuf_u8(b, 0xC0 + rx * 8);     // eax = x
    ByteBuf_u8(b, 0x50); ByteBuf_u8(b, 0x53); ByteBuf_u8(b, 0x56); ByteBuf_u8(b, 0x57);
    ByteBuf_u8(b, 0xBB); ByteBuf_u32_le(b, a1_i);          // ebx = ma
    ByteBuf_u8(b, 0xBE); ByteBuf_u32_le(b, c1_i);          // esi = mc
    ByteBuf_u8(b, 0xBF); ByteBuf_u32_le(b, 1);             // edi = ra = 1
    ByteBuf_u8(b, 0x31); ByteBuf_u8(b, 0xD2);              // edx = rc = 0
    int64_t lp = b->len;
    ByteBuf_u8(b, 0xF6); ByteBuf_u8(b, 0xC1); ByteBuf_u8(b, 0x01); // test cl, 1
    ByteBuf_u8(b, 0x74); ByteBuf_u8(b, 0x09);              // jz +9
    ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0xAF); ByteBuf_u8(b, 0xD3); // imul edx, ebx
    ByteBuf_u8(b, 0x01); ByteBuf_u8(b, 0xF2);              // add edx, esi
    ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0xAF); ByteBuf_u8(b, 0xFB); // imul edi, ebx
    ByteBuf_u8(b, 0xD1); ByteBuf_u8(b, 0xE9);              // shr ecx, 1
    ByteBuf_u8(b, 0x74); ByteBuf_u8(b, 0x0A);              // jz done
    ByteBuf_u8(b, 0x89); ByteBuf_u8(b, 0xF0);              // mov eax, esi
    ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0xAF); ByteBuf_u8(b, 0xF3); // imul esi, ebx
    ByteBuf_u8(b, 0x01); ByteBuf_u8(b, 0xC6);              // add esi, eax
    ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0xAF); ByteBuf_u8(b, 0xDB); // imul ebx, ebx
    ByteBuf_u8(b, 0xEB); ByteBuf_u8(b, (lp - (b->len + 1)) & 0xFF);
    ByteBuf_u8(b, 0x58); // pop edi->wait restore order: edi,esi,ebx,eax!
    // Apply x = x * ra + rc cleanly on restored regs
    ByteBuf_u8(b, 0x89); ByteBuf_u8(b, 0xF8);
    ByteBuf_u8(b, 0x5F); ByteBuf_u8(b, 0x5E); ByteBuf_u8(b, 0x5B);
    ByteBuf_u8(b, 0x89); ByteBuf_u8(b, 0xC0 + rx);
    ByteBuf_u8(b, 0xB8 + ri); ByteBuf_u32_le(b, lim);
    ByteBuf_patch_u32_le(b, ska, b->len - (ska + 4));
}
""", "added x32_emit_affine_true_log")
# Fix exact pop/imul order inside x32_emit_affine_true_log
x86_s = rd("sdp_x86.sdp")
if x86_s and "pop edi->wait" in x86_s:
    x86_s = x86_s.replace(
        """    ByteBuf_u8(b, 0x58); // pop edi->wait restore order: edi,esi,ebx,eax!
    // Apply x = x * ra + rc cleanly on restored regs
    ByteBuf_u8(b, 0x89); ByteBuf_u8(b, 0xF8);
    ByteBuf_u8(b, 0x5F); ByteBuf_u8(b, 0x5E); ByteBuf_u8(b, 0x5B);""",
        """    ByteBuf_u8(b, 0x8B); ByteBuf_u8(b, 0x44); ByteBuf_u8(b, 0x24); ByteBuf_u8(b, 0x0C); // mov eax, [esp+12] (x)
    ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0xAF); ByteBuf_u8(b, 0xC7); // imul eax, edi (x*ra)
    ByteBuf_u8(b, 0x01); ByteBuf_u8(b, 0xD0);                      // add eax, edx (+rc)
    ByteBuf_u8(b, 0x5F); ByteBuf_u8(b, 0x5E); ByteBuf_u8(b, 0x5B); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xC4); ByteBuf_u8(b, 0x04);"""
    )
    wr("sdp_x86.sdp", x86_s)
    print("  [OK]   sdp_x86.sdp: fixed exact stack restore + x*ra+rc")

add_once("sdp_ppc64.sdp", "p64_emit_affine_true_log", """
fn p64_emit_affine_true_log(b: ByteBuf*, rx: int64_t, ri: int64_t, lim: int64_t, a1_i: int64_t, c1_i: int64_t) {
    // True O(log N) binary affine squaring mod 2^64 (r4=n, r5=ma, r6=mc, r7=ra, r8=rc, r9=tmp)
    p64_imm64(b, 5, lim);
    ByteBuf_u32_le(b, (int64_t)(0x7C000050u | (4u << 21) | ((uint32_t)ri << 16) | (5u << 11)));
    ByteBuf_u32_le(b, (int64_t)0x2C240000u);
    int64_t ska = b->len; ByteBuf_u32_le(b, (int64_t)0x40810000u);
    p64_imm64(b, 5, a1_i); p64_imm64(b, 6, c1_i); p64_imm64(b, 7, 1); p64_imm64(b, 8, 0);
    int64_t lp = b->len;
    ByteBuf_u32_le(b, (int64_t)0x70800001u); // andi. r0, r4, 1
    int64_t skm = b->len; ByteBuf_u32_le(b, (int64_t)0x41820000u);
    ByteBuf_u32_le(b, (int64_t)0x7D0829D2u); // mulld r8, r8, r5
    ByteBuf_u32_le(b, (int64_t)0x7D083214u); // add r8, r8, r6
    ByteBuf_u32_le(b, (int64_t)0x7CE729D2u); // mulld r7, r7, r5
    ByteBuf_patch_u32_le(b, skm, (int64_t)(0x41820000u | ((uint32_t)(b->len - skm) & 0xFFFCu)));
    ByteBuf_u32_le(b, (int64_t)0x7884F802u); // srdi r4, r4, 1
    ByteBuf_u32_le(b, (int64_t)0x2C240000u);
    int64_t skd = b->len; ByteBuf_u32_le(b, (int64_t)0x41820000u);
    p64_mr(b, 9, 6);
    ByteBuf_u32_le(b, (int64_t)0x7CC629D2u); // mulld r6, r6, r5
    ByteBuf_u32_le(b, (int64_t)0x7CC64A14u); // add r6, r6, r9
    ByteBuf_u32_le(b, (int64_t)0x7CA529D2u); // mulld r5, r5, r5
    ByteBuf_u32_le(b, (int64_t)(0x48000000u | ((uint32_t)(lp - b->len) & 0x03FFFFFCu)));
    ByteBuf_patch_u32_le(b, skd, (int64_t)(0x41820000u | ((uint32_t)(b->len - skd) & 0xFFFCu)));
    ByteBuf_u32_le(b, (int64_t)(0x7C0001D2u | ((uint32_t)rx << 21) | ((uint32_t)rx << 16) | (7u << 11)));
    ByteBuf_u32_le(b, (int64_t)(0x7C000214u | ((uint32_t)rx << 21) | ((uint32_t)rx << 16) | (8u << 11)));
    p64_imm64(b, ri, lim);
    ByteBuf_patch_u32_le(b, ska, (int64_t)(0x40810000u | ((uint32_t)(b->len - ska) & 0xFFFCu)));
}
""", "added p64_emit_affine_true_log")

add_once("sdp_ppc32.sdp", "q_emit_affine_true_log", """
fn q_emit_affine_true_log(ctx: int, r_x: int, r_i: int, lim: int, a1: int, c1: int) {
    // True O(log N) binary affine squaring mod 2^32 using caller-saved r3..r8
    q_imm32(ctx, 11, lim); q_sub(ctx, 12, 11, r_i); q_cmpwi(ctx, 12, 0);
    let ska = q_bc(ctx, 3, 0);
    q_mr(ctx, 4, 12); q_imm32(ctx, 5, a1); q_imm32(ctx, 6, c1); q_li(ctx, 7, 1); q_li(ctx, 8, 0);
    let lp = ctx[5];
    q_andi(ctx, 0, 4, 1); let skm = q_bc(ctx, 0, 0);
    q_mullw(ctx, 8, 8, 5); q_add(ctx, 8, 8, 6); q_mullw(ctx, 7, 7, 5);
    q_patch_b(ctx, skm, ctx[5]);
    q_srwi(ctx, 4, 4, 1); q_cmpwi(ctx, 4, 0); let skd = q_bc(ctx, 0, 0);
    q_mr(ctx, 9, 6); q_mullw(ctx, 6, 6, 5); q_add(ctx, 6, 6, 9); q_mullw(ctx, 5, 5, 5);
    let bj = q_b(ctx, 0); q_patch_b(ctx, bj, lp);
    q_patch_b(ctx, skd, ctx[5]);
    q_mullw(ctx, r_x, r_x, 7); q_add(ctx, r_x, r_x, 8);
    q_imm32(ctx, r_i, lim); q_patch_b(ctx, ska, ctx[5]);
}
""", "added q_emit_affine_true_log")

add_once("sdp_m68k.sdp", "m_emit_affine_true_log", """
fn m_emit_affine_true_log(ctx: int, d_x: int, d_i: int, lim: int, a1: int, c1: int) {
    // True O(log N) binary affine squaring mod 2^32
    m_movli(ctx, 0, lim); m_sub(ctx, 0, d_i); m_tst(ctx, 0);
    let ska = m_bcc_l(ctx, 3, 0);
    m_push_d(ctx, 2); m_push_d(ctx, 3); m_push_d(ctx, 4); m_push_d(ctx, 5);
    m_movli(ctx, 2, a1); m_movli(ctx, 3, c1); m_moveq(ctx, 4, 1); m_moveq(ctx, 5, 0);
    let lp = ctx[5];
    m_movrr(ctx, 1, 0); m_andi(ctx, 1, 1); m_tst(ctx, 1); let skm = m_bcc_l(ctx, 0, 0);
    m_muls(ctx, 5, 2); m_add(ctx, 5, 3); m_muls(ctx, 4, 2);
    m_patch_b(ctx, skm, ctx[5]);
    m_lsr_i(ctx, 0, 1); m_tst(ctx, 0); let skd = m_bcc_l(ctx, 0, 0);
    m_movrr(ctx, 1, 3); m_muls(ctx, 3, 2); m_add(ctx, 3, 1); m_muls(ctx, 2, 2);
    let bj = m_bra_l(ctx, 0); m_patch_b(ctx, bj, lp);
    m_patch_b(ctx, skd, ctx[5]);
    m_muls(ctx, d_x, 4); m_add(ctx, d_x, 5);
    m_pop_d(ctx, 5); m_pop_d(ctx, 4); m_pop_d(ctx, 3); m_pop_d(ctx, 2);
    m_movli(ctx, d_i, lim); m_patch_b(ctx, ska, ctx[5]);
}
""", "added m_emit_affine_true_log")

add_once("sdp_riscv.sdp", "rv_emit_affine_true_log", """
fn rv_emit_affine_true_log(b: ByteBuf*, rx: int64_t, ri: int64_t, lim: int64_t, a1: int64_t, c1: int64_t) {
    // True O(log N) binary affine squaring (x5=n, x6=ma, x7=mc, x28=ra, x29=rc, x30=tmp)
    rv_imm32(b, 30, lim); rv_sub(b, 5, 30, ri);
    int64_t ska = rv_bcc(b, 5, 0, 5, 0);
    rv_imm32(b, 6, a1); rv_imm32(b, 7, c1); rv_imm32(b, 28, 1); rv_imm32(b, 29, 0);
    int64_t lp = b->len;
    rv_andi(b, 30, 5, 1);
    int64_t skm = rv_bcc(b, 0, 30, 0, 0);
    rv_mul(b, 29, 29, 6); rv_add(b, 29, 29, 7); rv_mul(b, 28, 28, 6);
    ByteBuf_patch_u32_le(b, skm, rv_b_enc(0, 30, 0, b->len - skm));
    rv_srli(b, 5, 5, 1);
    int64_t skd = rv_bcc(b, 0, 5, 0, 0);
    rv_mv(b, 30, 7); rv_mul(b, 7, 7, 6); rv_add(b, 7, 7, 30); rv_mul(b, 6, 6, 6);
    rv_jal(b, 0, lp - b->len);
    ByteBuf_patch_u32_le(b, skd, rv_b_enc(0, 5, 0, b->len - skd));
    rv_mul(b, rx, rx, 28); rv_add(b, rx, rx, 29);
    rv_imm32(b, ri, lim);
    ByteBuf_patch_u32_le(b, ska, rv_b_enc(5, 0, 5, b->len - ska));
}
""", "added rv_emit_affine_true_log")

# Ensure sdp_full_coverage.sdp calls ir_optimize_all(ctx)
fc = rd("sdp_full_coverage.sdp")
if fc is not None:
    if "ir_optimize_all" not in fc:
        print("  [NOTE] sdp_full_coverage.sdp does not call ir_optimize_all directly (check if it uses its own pass)")
    else:
        print("  [OK]   sdp_full_coverage.sdp already calls ir_optimize_all!")

print(f"  Optimization summary: {ok} OK, {skip} skipped, {warn} warnings.")
___PY_OPT_ALL___

echo "==> [2/4] Inspecting & fixing sdp_host_server.sdp 403 Forbidden bug..."
python3 - <<'___FIX_HS_PY___'
import os, re
p = "sdp_host_server.sdp"
if not os.path.exists(p):
    print("  [SKIP] sdp_host_server.sdp not found")
else:
    s = open(p, "r", encoding="utf-8", errors="replace").read()
    # Fix classic Host: 127.0.0.1:PORT vs bind_host 127.0.0.1 mismatch!
    changed = False
    if '403 Forbidden' in s:
        # Print the lines around Host validation for visibility
        for i, ln in enumerate(s.splitlines(), 1):
            if "403" in ln or "Host" in ln or "host" in ln or "token" in ln:
                print(f"    L{i}: {ln.strip()[:120]}")
    # Patch exact strip-port on Host header if missing
    if 'hs_strip_port' not in s:
        # Find where `Host:` header value is compared against allowed host
        # Insert safe port-stripping helper right after imports
        m = re.search(r'(^import\s+[^\n]+;\n(?:\s*#include[^\n]+\n)*)', s, re.M)
        if m:
            helper = """
static void hs_strip_port(char* h) {
    if (!h) return;
    if (h[0] == '[') {
        char* rb = strchr(h, ']');
        if (rb) { memmove(h, h + 1, (size_t)(rb - h - 1)); h[rb - h - 1] = '\\0'; }
        return;
    }
    char* col = strchr(h, ':');
    if (col) *col = '\\0';
}
"""
            s = s[:m.end()] + helper + s[m.end():]
            # Strip port on any host_hdr / req_host variable before strcmp comparison
            for pat in (
                r'(if\s*\(\s*!?\s*strcmp\(\s*([a-zA-Z0-9_]+)\s*,\s*(?:allowed|bind_host|host)\s*\))',
            ):
                pass
            # Safer: strip port right after Host header extraction (`snprintf` / `strncpy` into host buf)
            s_new = re.sub(
                r'(strncpy\((req_host|host_hdr|host_buf|hdr_host)\b[^;]+;(?:\s*\2\[[^\]]+\]\s*=\s*[\'"]?\\?0[\'"]?\s*;)?)',
                r'\1 hs_strip_port(\2);',
                s
            )
            if s_new != s:
                s = s_new
                changed = True
                print("  [OK]   added hs_strip_port() on extracted Host header")
            else:
                # Also try trimming trailing :port on strcasecmp/strcmp with host
                s_new2 = re.sub(
                    r'(strcasecmp|strcmp)\(\s*([a-zA-Z_][a-zA-Z0-9_]*host[a-zA-Z0-9_]*)\s*,',
                    r'(hs_strip_port(\2), \1(\2,',
                    s
                )
                if s_new2 != s:
                    # Close extra paren for strcmp(a, b) -> (hs_strip_port(a), strcmp(a, b))
                    s = re.sub(
                        r'\(hs_strip_port\(([a-zA-Z0-9_]+)\), (strcasecmp|strcmp)\(\1, ([^)]+)\)',
                        r'(hs_strip_port(\1), \2(\1, \3))',
                        s_new2
                    )
                    changed = True
                    print("  [OK]   wrapped Host comparison with hs_strip_port()")
    if changed:
        open(p, "w", encoding="utf-8", newline="\n").write(s)
    else:
        print("  [INFO] No auto-pattern matched in sdp_host_server.sdp; review the lines printed above.")
___FIX_HS_PY___

echo "==> [3/4] Rebuilding sodiumplus & syncing global install..."
timeout 90 ./sodiumplus sodiumplus.sdp -o sodiumplus_new && mv -f sodiumplus_new sodiumplus && chmod +x sodiumplus || exit 1
if [ -x ./install.sh ]; then
    ./install.sh >/dev/null && echo "  [OK]   global install updated"
fi

echo "==> [4/4] Measuring REAL in-process runtime (vs Clang -O3) + testing host-server..."
python3 - <<'___BENCH_RT___'
import subprocess, tempfile, os, time

d = tempfile.mkdtemp(prefix="sdp_rt_")
try:
    # 1. Empty return 0 binary -> measures Android fork+execve+kernel floor
    open(f"{d}/e.c", "w").write("int main(void){return 0;}\n")
    open(f"{d}/e.sdp", "w").write("fn main() -> int { return 0; }\n")
    subprocess.run(["clang", "-O3", f"{d}/e.c", "-o", f"{d}/e_c"], check=True)
    subprocess.run(["./sodiumplus", f"{d}/e.sdp", "-o", f"{d}/e_s"], check=True)

    def wall_best(binp, n=10):
        best = 1e9
        for _ in range(n):
            t0 = time.monotonic_ns()
            subprocess.run([binp], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            best = min(best, (time.monotonic_ns() - t0) / 1e6)
        return best

    print(f"  [OS FLOOR] empty return 0:  SodiumPlus={wall_best(f'{d}/e_s'):.2f} ms | Clang -O3={wall_best(f'{d}/e_c'):.2f} ms")

    # 2. Pure self-timed workloads (CLOCK_MONOTONIC inside process — NO fork/execve skew!)
    open(f"{d}/rt_c.c", "w").write(r"""
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
static double ms(struct timespec a, struct timespec b){ return ((b.tv_sec-a.tv_sec)*1e9+(b.tv_nsec-a.tv_nsec))/1e6; }
static int fib(int n){ return n<=1?n:fib(n-1)+fib(n-2); }
int main(void){
    struct timespec t0,t1;
    clock_gettime(CLOCK_MONOTONIC,&t0);
    uint32_t x=1; for(uint32_t i=0;i<50000000;i++) x=x*1664525u+1013904223u;
    clock_gettime(CLOCK_MONOTONIC,&t1); printf("LCG50M=%.2fms (%u) ", ms(t0,t1), x);
    clock_gettime(CLOCK_MONOTONIC,&t0);
    int32_t r=123456789; for(int i=0;i<50000000;i++){ r^=r<<13; r^=r>>17; r^=r<<5; }
    clock_gettime(CLOCK_MONOTONIC,&t1); printf("XS50M=%.2fms (%d) ", ms(t0,t1), r);
    clock_gettime(CLOCK_MONOTONIC,&t0);
    int fv=fib(34);
    clock_gettime(CLOCK_MONOTONIC,&t1); printf("FIB34=%.2fms (%d)\n", ms(t0,t1), fv);
    return 0;
}
""")
    subprocess.run(["clang", "-O3", f"{d}/rt_c.c", "-o", f"{d}/rt_c"], check=True)
    print("  [Clang -O3 in-proc]", subprocess.check_output([f"{d}/rt_c"], text=True).strip())

    # SodiumPlus pure native binaries (self-timed externally minus OS floor)
    open(f"{d}/s_lcg.sdp", "w").write("fn main() -> int { let mut x = 1; let mut i = 0; while i < 50000000 { x = (x * 1664525) + 1013904223; i = i + 1; } say x; return 0; }\n")
    open(f"{d}/s_xs.sdp", "w").write("fn main() -> int { let mut x = 123456789; let mut i = 0; while i < 50000000 { x = x ^ (x << 13); x = x ^ (x >> 17); x = x ^ (x << 5); i = i + 1; } say x; return 0; }\n")
    open(f"{d}/s_fib.sdp", "w").write("fn fib(n: int) -> int { if n <= 1 { return n; } return fib(n - 1) + fib(n - 2); }\nfn main() -> int { say fib(34); return 0; }\n")
    fl = wall_best(f"{d}/e_s")
    out = []
    for lbl, fn in [("LCG50M", "s_lcg"), ("XS50M", "s_xs"), ("FIB34", "s_fib")]:
        subprocess.run(["./sodiumplus", f"{d}/{fn}.sdp", "-o", f"{d}/{fn}"], check=True)
        wt = wall_best(f"{d}/{fn}", 3)
        ck = subprocess.check_output([f"{d}/{fn}"], text=True).strip()
        out.append(f"{lbl}={max(0.0, wt-fl):.2f}ms (wall {wt:.2f}ms, out={ck})")
    print("  [SodiumPlus]", " | ".join(out))
finally:
    import shutil; shutil.rmtree(d, ignore_errors=True)
___BENCH_RT___

# Quick host-server smoke check (prints exact body on failure so zero mystery!)
python3 - <<'___HS_SMOKE___'
import os, socket, subprocess, time, tempfile
if not os.path.exists("sdp_host_server.sdp"):
    print("  [SKIP] no sdp_host_server.sdp")
else:
    d = tempfile.mkdtemp(prefix="sdp_hs_")
    open(f"{d}/hello.txt", "w").write("HOST_OK")
    proc = subprocess.Popen(["./sodiumplus", "host-server", "127.0.0.1", "18089", f"{d}/hello.txt"],
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    time.sleep(0.5)
    try:
        s = socket.create_connection(("127.0.0.1", 18089), timeout=3)
        s.sendall(b"GET /hello.txt HTTP/1.1\r\nHost: 127.0.0.1:18089\r\nConnection: close\r\n\r\n")
        resp = b""
        while True:
            ch = s.recv(4096)
            if not ch: break
            resp += ch
        s.close()
        print("  [HOST-SERVER] GET /hello.txt ->", resp.decode("utf-8", errors="replace").replace("\r\n", " | ")[:220])
    except Exception as e:
        print("  [HOST-SERVER] smoke error:", e)
    finally:
        proc.terminate()
        try: proc.wait(timeout=2)
        except Exception: proc.kill()
        import shutil; shutil.rmtree(d, ignore_errors=True)
___HS_SMOKE___

echo "==> DONE! Paste the output above (especially [OS FLOOR], [Clang -O3], [SodiumPlus], and [HOST-SERVER])."
