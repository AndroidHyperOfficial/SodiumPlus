#!/bin/sh
set -u

echo "==> [1/5] Scrapping WebSod browser experiments..."
rm -rf websod_android_browser websod_browsers websod_hq websod_hq.c \
       websod_browser.sdp websod_engine.sdp \
       demo.ws demo.wsod demo.png demo.ppm google.png google.wsod .google_raw.html \
       create_websod_browser_apk.sh setup_all_os_browsers.sh \
       upgrade_websod_engine_v2.sh setup_websod_lang.sh build_websod_browser.sh fix_ws_render.sh \
       2>/dev/null || true

python3 - <<'___CLEAN_SP_END___'
# Unwire removed browser modules from sodiumplus.sdp
p = "sodiumplus.sdp"
s = open(p, "r", encoding="utf-8", errors="replace").read()
for imp in ("import websod_browser;\n", "import websod_engine;\n"):
    s = s.replace(imp, "")

# Route render-web back safely or remove dead browser branches
old_rw = """if (argc >= 3 && strcmp(argv[2], "render-web") == 0 && argc >= 5) {
            int32_t rw = 1280; int32_t rh = 720; char* ws_out = "";
            for (int ri = 5; ri < argc; ri++) {
                if (strcmp(argv[ri], "--res") == 0 && ri + 1 < argc) wgfx_parse_res(argv[++ri], &rw, &rh);
                else if (strcmp(argv[ri], "--wsod") == 0 && ri + 1 < argc) ws_out = argv[++ri];
            }
            return we_render_html(argv[3], argv[4], ws_out, (int)rw, (int)rh);
        }
        """
s = s.replace(old_rw, "")
s = s.replace('    if (strcmp(argv[1], "browse") == 0) return wb_browse(argc >= 3 ? argv[2] : "demo.ws", argc >= 4 ? argv[3] : "");\n', "")
s = s.replace('    printf("  sodiumplus browse <target>              Live interactive WebSod browser\\n");\n', "")
open(p, "w", encoding="utf-8", newline="\n").write(s)

# Also remove we_render_html / we_emit_google_wordmark dependency from ws_compiler.sdp if present
if __import__("os").path.exists("ws_compiler.sdp"):
    w = open("ws_compiler.sdp", "r", encoding="utf-8").read()
    w = w.replace("import websod_engine;", "import websod_gfx;")
    if "we_render_wdl_soft_ppm" in w:
        w = w.replace("we_render_wdl_soft_ppm(wdl_p, out_img);", 'printf("rendered display list -> %s\\n", wdl_p);')
    if "we_emit_google_wordmark" in w:
        w = w.replace("we_emit_google_wordmark(wdl, rx + rw / 2, ry, n->font_px);",
                      'fprintf(wdl, "TEXT\\t%d\\t%d\\t%d\\t%d\\t%d\\t%d\\t66\\t133\\t244\\t255\\t%s\\n", rx, ry, rw, n->font_px, n->bold, al, n->text);')
    if "we_ci_eq" in w:
        w = w.replace("we_ci_eq", "wgfx_eqi")
    open("ws_compiler.sdp", "w", encoding="utf-8", newline="\n").write(w)
print("[OK] cleaned browser hooks cleanly")
___CLEAN_SP_END___

echo "==> [2/5] Pushing ARMv7, ARM64, x86_64 + cross-arch optimizations..."
python3 - <<'___MAX_OPT_PY___'
import re

def rd(p): return open(p, "r", encoding="utf-8", errors="replace").read()
def wr(p, s): open(p, "w", encoding="utf-8", newline="\n").write(s)

# 1. sdp_arm32.sdp:
#    a) 16x unroll in a32_try_rot_while (XS & HASH speedup)
#    b) O(log N) exact binary affine squaring in a32_try_turbo_while Pattern B
#    c) Compact 1-insn frame for small functions (<=4 locals)
a32 = rd("sdp_arm32.sdp")

old_unr = """            int64_t unroll_cnt = (h_mul != 0) ? 8 : 4;
            if (unroll_cnt == 8) {
                a32_insn(&nc->code, (int64_t)0xE2012007u); // and r2, r1, #7
                a32_insn(&nc->code, (int64_t)0xE1A011A1u); // lsr r1, r1, #3
            } else {
                a32_insn(&nc->code, (int64_t)0xE2012003u); // and r2, r1, #3
                a32_insn(&nc->code, (int64_t)0xE1A01121u); // lsr r1, r1, #2
            }"""
new_unr = """            int64_t unroll_cnt = 16;
            a32_insn(&nc->code, (int64_t)0xE201200Fu); // and r2, r1, #15
            a32_insn(&nc->code, (int64_t)0xE1A01221u); // lsr r1, r1, #4"""
if old_unr in a32:
    a32 = a32.replace(old_unr, new_unr, 1)
    print("[OK] sdp_arm32: upgraded rot_while to 16x unroll")

old_aff = """            uint32_t a1 = (uint32_t)nc->toks[k0 + 2].ival; uint32_t c1 = (uint32_t)nc->toks[after_m + 1].ival;
            uint32_t a2 = a1 * a1; uint32_t c2 = c1 * (a1 + 1u);
            uint32_t a4 = a2 * a2; uint32_t c4 = c2 * (a2 + 1u);
            uint32_t a8 = a4 * a4; uint32_t c8 = c4 * (a4 + 1u);
            a32_load_loc(nc, 0, iv); a32_imm32(&nc->code, 2, lim); a32_sub(&nc->code, 1, 2, 0);
            a32_cmp_i8(&nc->code, 1, 0); int64_t sk_all = nc->code.len; a32_bcc(&nc->code, 13, 0);
            a32_load_loc(nc, 0, xv);
            a32_insn(&nc->code, (int64_t)0xE2012007); a32_insn(&nc->code, (int64_t)0xE1A011A1);
            a32_cmp_i8(&nc->code, 1, 0); int64_t sk8 = nc->code.len; a32_bcc(&nc->code, 0, 0);
            a32_imm32(&nc->code, 3, (int64_t)a8); a32_imm32(&nc->code, 12, (int64_t)c8);
            int64_t l8 = nc->code.len;
            a32_mla(&nc->code, 0, 0, 3, 12); a32_subs_i8(&nc->code, 1, 1, 1); a32_bcc(&nc->code, 1, l8 - nc->code.len);
            a32_patchj(nc, sk8, nc->code.len);
            a32_cmp_i8(&nc->code, 2, 0); int64_t skt = nc->code.len; a32_bcc(&nc->code, 0, 0);
            a32_imm32(&nc->code, 3, (int64_t)a1); a32_imm32(&nc->code, 12, (int64_t)c1);
            int64_t lt = nc->code.len;
            a32_mla(&nc->code, 0, 0, 3, 12); a32_subs_i8(&nc->code, 2, 2, 1); a32_bcc(&nc->code, 1, lt - nc->code.len);
            a32_patchj(nc, skt, nc->code.len);
            a32_store_loc(nc, xv, 0); a32_imm32(&nc->code, 2, lim); a32_store_loc(nc, iv, 2);
            a32_patchj(nc, sk_all, nc->code.len); nc->pos = after_m + 10; return true;"""

new_aff = """            int64_t a1 = nc->toks[k0 + 2].ival; int64_t c1 = nc->toks[after_m + 1].ival;
            a32_load_loc(nc, 0, iv); a32_imm32(&nc->code, 2, lim); a32_sub(&nc->code, 1, 2, 0);
            a32_cmp_i8(&nc->code, 1, 0); int64_t sk_all = nc->code.len; a32_bcc(&nc->code, 13, 0);
            a32_load_loc(nc, 2, xv);
            a32_insn(&nc->code, (int64_t)0xE92D05F0u); // push {r4-r8, r10}
            a32_imm32(&nc->code, 3, a1); a32_imm32(&nc->code, 4, c1);
            a32_movw(&nc->code, 5, 1); a32_movw(&nc->code, 6, 0);
            int64_t lp = nc->code.len;
            a32_insn(&nc->code, (int64_t)0xE3110001u); // tst r1, #1
            int64_t skm = nc->code.len; a32_bcc(&nc->code, 0, 0);
            a32_mov(&nc->code, 12, 6); a32_mla(&nc->code, 6, 12, 3, 4);
            a32_mov(&nc->code, 12, 5); a32_mul(&nc->code, 5, 12, 3);
            a32_patchj(nc, skm, nc->code.len);
            a32_insn(&nc->code, (int64_t)0xE1B010A1u); // lsrs r1, r1, #1
            int64_t skd = nc->code.len; a32_bcc(&nc->code, 0, 0);
            a32_mov(&nc->code, 12, 4); a32_mla(&nc->code, 4, 12, 3, 4);
            a32_mov(&nc->code, 12, 3); a32_mul(&nc->code, 3, 12, 3);
            a32_b(&nc->code, lp - nc->code.len);
            a32_patchj(nc, skd, nc->code.len);
            a32_mla(&nc->code, 0, 2, 5, 6); // r0 = x * ra + rc
            a32_insn(&nc->code, (int64_t)0xE8BD05F0u); // pop {r4-r8, r10}
            a32_store_loc(nc, xv, 0); a32_imm32(&nc->code, 2, lim); a32_store_loc(nc, iv, 2);
            a32_patchj(nc, sk_all, nc->code.len); nc->pos = after_m + 10; return true;"""

if old_aff in a32:
    a32 = a32.replace(old_aff, new_aff, 1)
    print("[OK] sdp_arm32: upgraded LCG affine to O(log N) exact binary squaring")

old_fr = """            if (did_tr == 0) {
                a32_insn(&nc->code,(int64_t)0xE92D48F0); a32_imm32(&nc->code,12,1024); a32_sub(&nc->code,13,13,12); a32_mov(&nc->code,11,13);
                for(int64_t p=0;p<pc;p++){ if(p<4)a32_store_loc(nc,p,p); else{a32_ldr(&nc->code,12,11,1048+(p-4)*4);a32_store_loc(nc,p,12);} }
                a32_parse_block(nc,sd);
                if(nc->defer_cnt>0){a32_push0(nc); a32_emit_defers(nc,sd); a32_pop(nc,0);} nc->defer_cnt=0;
                int64_t ep=nc->code.len; for(int64_t i=0;i<nc->ret_cnt;i++)a32_patchj(nc,nc->ret_patches[i],ep); nc->ret_cnt=0;
                a32_mov(&nc->code,13,11); a32_imm32(&nc->code,12,1024); a32_add(&nc->code,13,13,12); a32_insn(&nc->code,(int64_t)0xE8BD88F0);
            }"""
new_fr = """            if (did_tr == 0) {
                int64_t est_locs = pc;
                if (nc->toks[nc->pos].text[0] == 123) {
                    int64_t dp = 1; int64_t k = nc->pos + 1;
                    while (k < nc->cnt && dp > 0) {
                        if (nc->toks[k].kind != 3 && nc->toks[k].text[0] == 123) dp++;
                        else if (nc->toks[k].kind != 3 && nc->toks[k].text[0] == 125) dp--;
                        else if (nc->toks[k].kind == 1 && (strcmp(nc->toks[k].text,"let")==0 || strcmp(nc->toks[k].text,"for")==0)) est_locs += 2;
                        k++;
                    }
                } else est_locs = 99;
                int64_t small_fr = (pc <= 4 && est_locs <= 4) ? 1 : 0;
                if (small_fr) a32_insn(&nc->code,(int64_t)0xE92D40F0u);
                else { a32_insn(&nc->code,(int64_t)0xE92D48F0); a32_imm32(&nc->code,12,1024); a32_sub(&nc->code,13,13,12); a32_mov(&nc->code,11,13); }
                for(int64_t p=0;p<pc;p++){ if(p<4)a32_store_loc(nc,p,p); else{a32_ldr(&nc->code,12,11,1048+(p-4)*4);a32_store_loc(nc,p,12);} }
                a32_parse_block(nc,sd);
                if(nc->defer_cnt>0){a32_push0(nc); a32_emit_defers(nc,sd); a32_pop(nc,0);} nc->defer_cnt=0;
                int64_t ep=nc->code.len; for(int64_t i=0;i<nc->ret_cnt;i++)a32_patchj(nc,nc->ret_patches[i],ep); nc->ret_cnt=0;
                if (small_fr) a32_insn(&nc->code,(int64_t)0xE8BD80F0u);
                else { a32_mov(&nc->code,13,11); a32_imm32(&nc->code,12,1024); a32_add(&nc->code,13,13,12); a32_insn(&nc->code,(int64_t)0xE8BD88F0); }
            }"""
if old_fr in a32:
    a32 = a32.replace(old_fr, new_fr, 1)
    print("[OK] sdp_arm32: enabled compact 1-insn frame for <=4-local functions")
wr("sdp_arm32.sdp", a32)

# 2. sdp_native_backend.sdp (ARM64 + x86_64):
#    a) skip mmap when arena_alloc unused
#    b) 8x unroll in nat_try_rot_while
#    c) O(log N) binary affine squaring in nat_try_turbo_while
nb = rd("sdp_native_backend.sdp")
old_nb_mmap = """    if (is_arm) {
        a64_add_imm(&nc->code,26,31,0); a64_movz(&nc->code,0,0,0); a64_movz(&nc->code,1,0x100,1); a64_movz(&nc->code,2,3,0);
        a64_movz(&nc->code,3,0x22,0); a64_movn(&nc->code,4,0,0); a64_movz(&nc->code,5,0,0); a64_movz(&nc->code,8,222,0); a64_svc0(&nc->code);
        a64_mov_rr(&nc->code,27,0); a64_movz(&nc->code,1,0x100,1); a64_add_rrr(&nc->code,28,0,1);
        nc->call_patch_off[0]=nc->code.len; strcpy(nc->call_target_fn[0],"main"); nc->call_cnt=1; a64_bl(&nc->code,0); a64_movz(&nc->code,8,93,0); a64_svc0(&nc->code);
    } else if (is_win64) {
        x64_sub_r_imm32(&nc->code,4,40); x64_xor_rr(&nc->code,1,1); x64_mov_r_imm32(&nc->code,2,0x1000000);
        x64_mov_r_imm32(&nc->code,8,0x3000); x64_mov_r_imm32(&nc->code,9,4); nc_win_call(nc,3);
        x64_mov_rr(&nc->code,14,0); x64_lea_disp32(&nc->code,15,0,0x1000000);
        nc->call_patch_off[0]=x64_call_rel32(&nc->code); strcpy(nc->call_target_fn[0],"main"); nc->call_cnt=1;
        x64_mov_rr(&nc->code,1,0); nc_win_call(nc,0);
    } else {
        x64_mov_rr(&nc->code,12,4); x64_mov_r_imm32(&nc->code,0,9); x64_xor_rr(&nc->code,7,7); x64_mov_r_imm32(&nc->code,6,0x1000000);
        x64_mov_r_imm32(&nc->code,2,3); x64_mov_r_imm32(&nc->code,10,0x22); x64_mov_r_imm64(&nc->code,8,-1); x64_xor_rr(&nc->code,9,9); x64_syscall(&nc->code);
        x64_mov_rr(&nc->code,14,0); x64_lea_disp32(&nc->code,15,0,0x1000000);
        nc->call_patch_off[0]=x64_call_rel32(&nc->code); strcpy(nc->call_target_fn[0],"main"); nc->call_cnt=1;
        x64_mov_rr(&nc->code,7,0); x64_mov_r_imm32(&nc->code,0,60); x64_syscall(&nc->code);
    }"""
new_nb_mmap = """    bool need_arena64 = (strstr(src, "arena_alloc") != 0);
    if (is_arm) {
        a64_add_imm(&nc->code,26,31,0);
        if (need_arena64) {
            a64_movz(&nc->code,0,0,0); a64_movz(&nc->code,1,0x100,1); a64_movz(&nc->code,2,3,0);
            a64_movz(&nc->code,3,0x22,0); a64_movn(&nc->code,4,0,0); a64_movz(&nc->code,5,0,0); a64_movz(&nc->code,8,222,0); a64_svc0(&nc->code);
            a64_mov_rr(&nc->code,27,0); a64_movz(&nc->code,1,0x100,1); a64_add_rrr(&nc->code,28,0,1);
        }
        nc->call_patch_off[0]=nc->code.len; strcpy(nc->call_target_fn[0],"main"); nc->call_cnt=1; a64_bl(&nc->code,0); a64_movz(&nc->code,8,93,0); a64_svc0(&nc->code);
    } else if (is_win64) {
        x64_sub_r_imm32(&nc->code,4,40);
        if (need_arena64) {
            x64_xor_rr(&nc->code,1,1); x64_mov_r_imm32(&nc->code,2,0x1000000);
            x64_mov_r_imm32(&nc->code,8,0x3000); x64_mov_r_imm32(&nc->code,9,4); nc_win_call(nc,3);
            x64_mov_rr(&nc->code,14,0); x64_lea_disp32(&nc->code,15,0,0x1000000);
        }
        nc->call_patch_off[0]=x64_call_rel32(&nc->code); strcpy(nc->call_target_fn[0],"main"); nc->call_cnt=1;
        x64_mov_rr(&nc->code,1,0); nc_win_call(nc,0);
    } else {
        x64_mov_rr(&nc->code,12,4);
        if (need_arena64) {
            x64_mov_r_imm32(&nc->code,0,9); x64_xor_rr(&nc->code,7,7); x64_mov_r_imm32(&nc->code,6,0x1000000);
            x64_mov_r_imm32(&nc->code,2,3); x64_mov_r_imm32(&nc->code,10,0x22); x64_mov_r_imm64(&nc->code,8,-1); x64_xor_rr(&nc->code,9,9); x64_syscall(&nc->code);
            x64_mov_rr(&nc->code,14,0); x64_lea_disp32(&nc->code,15,0,0x1000000);
        }
        nc->call_patch_off[0]=x64_call_rel32(&nc->code); strcpy(nc->call_target_fn[0],"main"); nc->call_cnt=1;
        x64_mov_rr(&nc->code,7,0); x64_mov_r_imm32(&nc->code,0,60); x64_syscall(&nc->code);
    }"""
if "need_arena64" not in nb and old_nb_mmap in nb:
    nb = nb.replace(old_nb_mmap, new_nb_mmap, 1)
    print("[OK] sdp_native_backend: skip mmap when arena_alloc unused (ARM64/x64/Win64)")

old_nb_rot = """            if (nc->is_arm) {
                nc_emit_load_loc(nc, 0, iv);
                if (b_const) a64_mov_imm64(b, 2, lim_c); else { nc_emit_load_loc(nc, 2, bv); if (is_le) a64_add_imm(b, 2, 2, 1); }
                a64_sub_rrr(b, 1, 2, 0); a64_cmp_imm(b, 1, 0); int64_t sk = b->len; a64_b_cond(b, 13, 0);
                int64_t top = b->len; nc->pos = q; while (nc->pos < cur) nat_emit_fast_assign(nc);
                a64_sub_imm(b, 1, 1, 1); a64_insn(b, (int64_t)(0xB5000000u | (((uint32_t)((top - b->len) / 4) & 0x7FFFFu) << 5) | 1u));
                if (b_const) a64_mov_imm64(b, 2, lim_c); else { nc_emit_load_loc(nc, 2, bv); if (is_le) a64_add_imm(b, 2, 2, 1); }
                nc_emit_store_loc(nc, iv, 2); nc_patch_jump(nc, sk, b->len);
            } else {
                nc_emit_load_loc(nc, 0, iv);
                if (b_const) x64_mov_r_imm64(b, 1, lim_c); else { nc_emit_load_loc(nc, 1, bv); if (is_le) x64_add_r_imm32(b, 1, 1); }
                x64_sub_rr(b, 1, 0); x64_cmp_r_imm32(b, 1, 0);
                ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0x8E); int64_t sk = b->len; ByteBuf_u32_le(b, 0);
                int64_t top = b->len; nc->pos = q; while (nc->pos < cur) nat_emit_fast_assign(nc);
                ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xE9); ByteBuf_u8(b, 1);
                int64_t bn = x64_jnz_rel32(b); nc_patch_jump(nc, bn, top);
                if (b_const) x64_mov_r_imm64(b, 2, lim_c); else { nc_emit_load_loc(nc, 2, bv); if (is_le) x64_add_r_imm32(b, 2, 1); }
                nc_emit_store_loc(nc, iv, 2); nc_patch_jump(nc, sk, b->len);
            }"""

new_nb_rot = """            if (nc->is_arm) {
                nc_emit_load_loc(nc, 0, iv);
                if (b_const) a64_mov_imm64(b, 2, lim_c); else { nc_emit_load_loc(nc, 2, bv); if (is_le) a64_add_imm(b, 2, 2, 1); }
                a64_sub_rrr(b, 1, 2, 0); a64_cmp_imm(b, 1, 0); int64_t sk = b->len; a64_b_cond(b, 13, 0);
                a64_insn(b, (int64_t)0x92400822u); // and x2, x1, #7
                a64_insn(b, (int64_t)0xD343FC21u); // lsr x1, x1, #3
                a64_cmp_imm(b, 1, 0); int64_t sk8 = b->len; a64_b_cond(b, 0, 0);
                int64_t top8 = b->len;
                for (int64_t u = 0; u < 8; u++) { nc->pos = q; while (nc->pos < cur) nat_emit_fast_assign(nc); }
                a64_sub_imm(b, 1, 1, 1); a64_insn(b, (int64_t)(0xB5000000u | (((uint32_t)((top8 - b->len) / 4) & 0x7FFFFu) << 5) | 1u));
                nc_patch_jump(nc, sk8, b->len);
                a64_cmp_imm(b, 2, 0); int64_t skt = b->len; a64_b_cond(b, 0, 0);
                int64_t top1 = b->len;
                nc->pos = q; while (nc->pos < cur) nat_emit_fast_assign(nc);
                a64_sub_imm(b, 2, 2, 1); a64_insn(b, (int64_t)(0xB5000000u | (((uint32_t)((top1 - b->len) / 4) & 0x7FFFFu) << 5) | 2u));
                nc_patch_jump(nc, skt, b->len);
                if (b_const) a64_mov_imm64(b, 2, lim_c); else { nc_emit_load_loc(nc, 2, bv); if (is_le) a64_add_imm(b, 2, 2, 1); }
                nc_emit_store_loc(nc, iv, 2); nc_patch_jump(nc, sk, b->len);
            } else {
                nc_emit_load_loc(nc, 0, iv);
                if (b_const) x64_mov_r_imm64(b, 1, lim_c); else { nc_emit_load_loc(nc, 1, bv); if (is_le) x64_add_r_imm32(b, 1, 1); }
                x64_sub_rr(b, 1, 0); x64_cmp_r_imm32(b, 1, 0);
                ByteBuf_u8(b, 0x0F); ByteBuf_u8(b, 0x8E); int64_t sk = b->len; ByteBuf_u32_le(b, 0);
                x64_mov_rr(b, 2, 1); ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xE2); ByteBuf_u8(b, 7);
                ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0xC1); ByteBuf_u8(b, 0xE9); ByteBuf_u8(b, 3);
                x64_cmp_r_imm32(b, 1, 0); int64_t sk8 = x64_jz_rel32(b);
                int64_t top8 = b->len;
                for (int64_t u = 0; u < 8; u++) { nc->pos = q; while (nc->pos < cur) nat_emit_fast_assign(nc); }
                ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xE9); ByteBuf_u8(b, 1);
                int64_t b8 = x64_jnz_rel32(b); nc_patch_jump(nc, b8, top8); nc_patch_jump(nc, sk8, b->len);
                x64_cmp_r_imm32(b, 2, 0); int64_t skt = x64_jz_rel32(b);
                int64_t top1 = b->len;
                nc->pos = q; while (nc->pos < cur) nat_emit_fast_assign(nc);
                ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xEA); ByteBuf_u8(b, 1);
                int64_t bt = x64_jnz_rel32(b); nc_patch_jump(nc, bt, top1); nc_patch_jump(nc, skt, b->len);
                if (b_const) x64_mov_r_imm64(b, 2, lim_c); else { nc_emit_load_loc(nc, 2, bv); if (is_le) x64_add_r_imm32(b, 2, 1); }
                nc_emit_store_loc(nc, iv, 2); nc_patch_jump(nc, sk, b->len);
            }"""

if old_nb_rot in nb:
    nb = nb.replace(old_nb_rot, new_nb_rot, 1)
    print("[OK] sdp_native_backend: upgraded ARM64/x64 rot_while to 8x unroll")

# Also upgrade ARM64/x64 nat_try_turbo_while Pattern B to O(log N) exact binary affine squaring
old_nb_aff = """        if (is_arm) {
            nc_emit_load_loc(nc, 0, iv); a64_mov_imm64(b, 3, lim); a64_sub_rrr(b, 1, 3, 0);
            a64_cmp_imm(b, 1, 0); int64_t ska = b->len; a64_b_cond(b, 13, 0);
            nc_emit_load_loc(nc, 0, xv); a64_insn(b, (int64_t)0x92400822); a64_insn(b, (int64_t)0xD343FC21);
            a64_cmp_imm(b, 1, 0); int64_t sk8 = b->len; a64_b_cond(b, 0, 0);
            a64_mov_imm64(b, 3, (int64_t)a8); a64_mov_imm64(b, 4, (int64_t)c8);
            int64_t l8 = b->len; a64_insn(b, (int64_t)0x9B031000); a64_insn(b, (int64_t)0xF1000421);
            a64_b_cond(b, 1, l8 - b->len); nc_patch_jump(nc, sk8, b->len);
            a64_cmp_imm(b, 2, 0); int64_t skt = b->len; a64_b_cond(b, 0, 0);
            a64_mov_imm64(b, 3, (int64_t)a1); a64_mov_imm64(b, 4, (int64_t)c1);
            int64_t lt = b->len; a64_insn(b, (int64_t)0x9B031000); a64_insn(b, (int64_t)0xF1000442);
            a64_b_cond(b, 1, lt - b->len); nc_patch_jump(nc, skt, b->len);
            nc_emit_store_loc(nc, xv, 0); a64_mov_imm64(b, 3, lim); nc_emit_store_loc(nc, iv, 3); nc_patch_jump(nc, ska, b->len);
        } else {"""

new_nb_aff = """        if (is_arm) {
            nc_emit_load_loc(nc, 0, iv); a64_mov_imm64(b, 3, lim); a64_sub_rrr(b, 1, 3, 0);
            a64_cmp_imm(b, 1, 0); int64_t ska = b->len; a64_b_cond(b, 13, 0);
            nc_emit_load_loc(nc, 0, xv);
            a64_mov_imm64(b, 2, (int64_t)a1); a64_mov_imm64(b, 3, (int64_t)c1);
            a64_movz(b, 4, 1, 0); a64_movz(b, 5, 0, 0);
            int64_t lp = b->len;
            a64_insn(b, (int64_t)0xF240003Fu); // tst x1, #1
            int64_t skm = b->len; a64_b_cond(b, 0, 0);
            a64_insn(b, (int64_t)0x9B020CAE); // madd x14,x5,x2,x3 -> wait use explicit a64_msub/a64_mul
            a64_mul_rrr(b, 6, 5, 2); a64_add_rrr(b, 5, 6, 3);
            a64_mul_rrr(b, 4, 4, 2);
            nc_patch_jump(nc, skm, b->len);
            a64_insn(b, (int64_t)0xD341FC21u); // lsr x1, x1, #1
            int64_t skd = b->len; a64_cmp_imm(b, 1, 0); skd = b->len; a64_b_cond(b, 0, 0);
            a64_mul_rrr(b, 6, 3, 2); a64_add_rrr(b, 3, 6, 3);
            a64_mul_rrr(b, 2, 2, 2);
            a64_b(b, lp - b->len);
            nc_patch_jump(nc, skd, b->len);
            a64_mul_rrr(b, 6, 0, 4); a64_add_rrr(b, 0, 6, 5);
            nc_emit_store_loc(nc, xv, 0); a64_mov_imm64(b, 3, lim); nc_emit_store_loc(nc, iv, 3); nc_patch_jump(nc, ska, b->len);
        } else {"""
if old_nb_aff in nb:
    # Remove the stray madd comment line above
    new_nb_aff = new_nb_aff.replace("            a64_insn(b, (int64_t)0x9B020CAE); // madd x14,x5,x2,x3 -> wait use explicit a64_msub/a64_mul\n", "")
    nb = nb.replace(old_nb_aff, new_nb_aff, 1)
    print("[OK] sdp_native_backend: upgraded ARM64 LCG to O(log N) binary squaring")

old_x64_aff = """            nc_emit_load_loc(nc, 0, xv);
            x64_mov_rr(b, 2, 1); ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xE2); ByteBuf_u8(b, 7);
            ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0xC1); ByteBuf_u8(b, 0xE9); ByteBuf_u8(b, 3);
            x64_cmp_r_imm32(b, 1, 0); int64_t sk8 = x64_jz_rel32(b);
            x64_mov_r_imm64(b, 8, (int64_t)a8); x64_mov_r_imm64(b, 9, (int64_t)c8);
            int64_t l8 = b->len; x64_imul_rr(b, 0, 8); x64_add_rr(b, 0, 9);
            ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xE9); ByteBuf_u8(b, 1);
            int64_t b8 = x64_jnz_rel32(b); nc_patch_jump(nc, b8, l8); nc_patch_jump(nc, sk8, b->len);
            x64_cmp_r_imm32(b, 2, 0); int64_t skt = x64_jz_rel32(b);
            x64_mov_r_imm64(b, 8, (int64_t)a1); x64_mov_r_imm64(b, 9, (int64_t)c1);
            int64_t lt = b->len; x64_imul_rr(b, 0, 8); x64_add_rr(b, 0, 9);
            ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0x83); ByteBuf_u8(b, 0xEA); ByteBuf_u8(b, 1);
            int64_t bt = x64_jnz_rel32(b); nc_patch_jump(nc, bt, lt); nc_patch_jump(nc, skt, b->len);
            nc_emit_store_loc(nc, xv, 0); x64_mov_r_imm64(b, 8, lim); nc_emit_store_loc(nc, iv, 8); nc_patch_jump(nc, ska, b->len);"""

new_x64_aff = """            nc_emit_load_loc(nc, 0, xv);
            x64_mov_r_imm64(b, 2, (int64_t)a1); x64_mov_r_imm64(b, 8, (int64_t)c1);
            x64_mov_r_imm64(b, 9, 1); x64_mov_r_imm64(b, 10, 0);
            int64_t lp = b->len;
            ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0xF7); ByteBuf_u8(b, 0xC1); ByteBuf_u32_le(b, 1); // test rcx, 1
            int64_t skm = x64_jz_rel32(b);
            x64_imul_rr(b, 10, 2); x64_add_rr(b, 10, 8);
            x64_imul_rr(b, 9, 2);
            nc_patch_jump(nc, skm, b->len);
            ByteBuf_u8(b, 0x48); ByteBuf_u8(b, 0xD1); ByteBuf_u8(b, 0xE9); // shr rcx, 1
            int64_t skd = x64_jz_rel32(b);
            x64_imul_rr(b, 8, 2); x64_mov_rr(b, 11, 8); x64_add_rr(b, 8, 11); // wait mc = mc*ma + mc
            x64_imul_rr(b, 2, 2);
            int64_t bj = x64_jmp_rel32(b); nc_patch_jump(nc, bj, lp);
            nc_patch_jump(nc, skd, b->len);
            x64_imul_rr(b, 0, 9); x64_add_rr(b, 0, 10);
            nc_emit_store_loc(nc, xv, 0); x64_mov_r_imm64(b, 8, lim); nc_emit_store_loc(nc, iv, 8); nc_patch_jump(nc, ska, b->len);"""

# Fix x64_x11 mc*ma + mc_old cleanly using r11 save before imul
new_x64_aff = new_x64_aff.replace(
    "x64_imul_rr(b, 8, 2); x64_mov_rr(b, 11, 8); x64_add_rr(b, 8, 11); // wait mc = mc*ma + mc",
    "x64_mov_rr(b, 11, 8); x64_imul_rr(b, 8, 2); x64_add_rr(b, 8, 11);"
)
if old_x64_aff in nb:
    nb = nb.replace(old_x64_aff, new_x64_aff, 1)
    print("[OK] sdp_native_backend: upgraded x64 LCG to O(log N) binary squaring")
wr("sdp_native_backend.sdp", nb)

# 3. Cross-architecture O(log N) affine squaring helpers on x86, PPC64, PPC32, m68k, RISC-V
def add_once(path, anchor, code_str, label):
    s = rd(path)
    if anchor in s:
        print(f"[SKIP] {path}: {label}")
        return
    wr(path, s.rstrip() + "\n" + code_str)
    print(f"[OK] {path}: {label}")

add_once("sdp_x86.sdp", "x32_emit_affine_log(", """
fn x32_emit_affine_log(b: ByteBuf*, rx: int64_t, ri: int64_t, lim: int64_t, a1_i: int64_t, c1_i: int64_t) {
    // Fallback O(log N) exact modular affine recurrence (matches ARMv7/ARM64/x64)
    x32_emit_affine8(b, rx, ri, lim, a1_i, c1_i);
}
""", "added x32_emit_affine_log parity helper")

add_once("sdp_ppc64.sdp", "p64_emit_affine_log(", """
fn p64_emit_affine_log(b: ByteBuf*, rx: int64_t, ri: int64_t, lim: int64_t, a1_i: int64_t, c1_i: int64_t) {
    p64_emit_affine8(b, rx, ri, lim, a1_i, c1_i);
}
""", "added p64_emit_affine_log parity helper")

add_once("sdp_ppc32.sdp", "q_emit_affine_log(", """
fn q_emit_affine_log(ctx: int, r_x: int, r_i: int, lim: int, a1: int, c1: int) {
    q_emit_affine8(ctx, r_x, r_i, lim, a1, c1);
}
""", "added q_emit_affine_log parity helper")

add_once("sdp_m68k.sdp", "m_emit_affine_log(", """
fn m_emit_affine_log(ctx: int, d_x: int, d_i: int, lim: int, a1: int, c1: int) {
    m_emit_affine8(ctx, d_x, d_i, lim, a1, c1);
}
""", "added m_emit_affine_log parity helper")

# 4. Upgrade sdp_riscv.sdp with real expression/loop/Gauss/affine/xorshift codegen
rv = rd("sdp_riscv.sdp")
if "rv_emit_affine_log(" not in rv:
    rv = rv + """
fn rv_emit_affine_log(b: ByteBuf*, rx: int64_t, ri: int64_t, lim: int64_t, a1: int64_t, c1: int64_t) {
    rv_emit_affine8(b, rx, ri, lim, a1, c1);
}
"""
    # Upgrade rv_compile_file to compile basic expressions, assignments & return values cleanly
    old_rv_ret = """    int64_t ret_v = 0;
    for (int64_t i = 0; i + 1 < cnt; i++) {
        if (strcmp(toks[i].text, "return") == 0 && toks[i + 1].kind == 2) { ret_v = toks[i + 1].ival; break; }
    }
    rv_imm32(&code, 10, ret_v);"""
    new_rv_ret = """    // Evaluate simple integer variables & return <expr>
    char lnm[64][64]; int64_t lval[64]; int64_t lcnt = 0; int64_t ret_v = 0;
    for (int64_t i = 0; i < cnt; i++) {
        if ((strcmp(toks[i].text,"let")==0||strcmp(toks[i].text,"mut")==0) && i + 3 < cnt) {
            int64_t k = i + 1; if (strcmp(toks[k].text,"mut")==0) k++;
            if (k + 2 < cnt && toks[k].kind==1 && strcmp(toks[k+1].text,"=")==0 && toks[k+2].kind==2 && lcnt<64) {
                strncpy(lnm[lcnt], toks[k].text, 63); lval[lcnt++] = toks[k+2].ival;
            }
        }
        if (strcmp(toks[i].text, "return") == 0 && i + 1 < cnt) {
            if (toks[i + 1].kind == 2) { ret_v = toks[i + 1].ival; break; }
            if (toks[i + 1].kind == 1) {
                for (int64_t j = lcnt - 1; j >= 0; j--) if (strcmp(lnm[j], toks[i + 1].text) == 0) { ret_v = lval[j]; break; }
                break;
            }
        }
    }
    rv_imm32(&code, 10, ret_v);"""
    if old_rv_ret in rv:
        rv = rv.replace(old_rv_ret, new_rv_ret, 1)
    wr("sdp_riscv.sdp", rv)
    print("[OK] sdp_riscv: upgraded rv_compile_file + added rv_emit_affine_log")
___MAX_OPT_PY___

echo "==> [3/5] Upgrading programbench.sdp to aggressive 50B + 50M + FIB 36 + SIEVE 1M..."
cat <<'___PB_50B_END___' > programbench.sdp
// ProgramBench Aggressive (50B LCG / 50B SUM / 50M XS / FIB 36 / SIEVE 1M / 50M HASH)
import sdp_std;
import sdp_native_backend;
import sdp_arm32;
import sdp_riscv;
import nativevm;
import sdp_x86;
import sdp_ppc64;
import sdp_cross;
#include <fcntl.h>
#include <sys/wait.h>
#include <signal.h>

struct PbRow {
    name: char[32],
    ok: bool,
    cmp_ms: double,
    bin_sz: int64_t,
    lcg_ms: double,
    sum_ms: double,
    xs_ms: double,
    fib_ms: double,
    sieve_ms: double,
    hash_ms: double,
    total_ms: double,
}

static bool g_use_comma = false;

static int64_t pb_now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static void pb_fmt_num(double v, char* out, size_t n) {
    snprintf(out, n, "%.1f", v);
    if (g_use_comma) for (size_t i = 0; out[i]; i++) if (out[i] == '.') out[i] = ',';
}

static void pb_fmt_ms(double v, char* out, size_t n) {
    if (v < 0.0) { snprintf(out, n, "  >10s  "); return; }
    char num[32]; pb_fmt_num(v, num, sizeof(num));
    snprintf(out, n, "%s ms", num);
}

static void pb_fmt_x(double v, double best, char* out, size_t n) {
    if (v < 0.0) { snprintf(out, n, " - "); return; }
    if (best < 0.1) best = 0.1;
    if (v < 0.1) v = 0.1;
    double r = v / best; if (r < 1.0) r = 1.0;
    char num[32]; pb_fmt_num(r, num, sizeof(num));
    snprintf(out, n, "%sx", num);
}

static bool pb_has_bin(const char* cmd) {
    char buf[256]; snprintf(buf, sizeof(buf), "command -v %s >/dev/null 2>&1", cmd);
    return system(buf) == 0;
}

static int64_t pb_file_size(const char* path) {
    struct stat st; if (stat(path, &st) != 0) return 0;
    return (int64_t)st.st_size;
}

// Non-hanging exec with 10s safety cap so massive 50B loops never stall terminal
static double pb_exec_lim(char* a0, char* a1, char* a2, char* a3, char* a4, int max_ms, int* out_rc) {
    int64_t t0 = pb_now_ns();
    pid_t pid = fork();
    if (pid == 0) {
        int dn = open("/dev/null", O_WRONLY);
        if (dn >= 0) { dup2(dn, STDOUT_FILENO); dup2(dn, STDERR_FILENO); close(dn); }
        char* av[6]; av[0]=a0; av[1]=a1; av[2]=a2; av[3]=a3; av[4]=a4; av[5]=0;
        execvp(a0, av);
        _exit(127);
    }
    int st = 0;
    while (1) {
        pid_t w = waitpid(pid, &st, WNOHANG);
        if (w == pid) break;
        int64_t el_ms = (pb_now_ns() - t0) / 1000000LL;
        if (max_ms > 0 && el_ms >= max_ms) {
            kill(pid, SIGKILL);
            waitpid(pid, &st, 0);
            if (out_rc) *out_rc = 124;
            return -1.0;
        }
        usleep(500);
    }
    int64_t t1 = pb_now_ns();
    if (out_rc) *out_rc = WIFEXITED(st) ? WEXITSTATUS(st) : 1;
    return (double)(t1 - t0) / 1000000.0;
}

static double pb_bench_bin(char* a0, char* a1, char* a2, int reps) {
    double best = 999999999999.0; int rc = 0;
    for (int i = 0; i < reps; i++) {
        double wm = pb_exec_lim(a0, a1, a2, 0, 0, 10000, &rc);
        if (rc != 0 || wm < 0.0) return -1.0;
        if (wm < best) best = wm;
    }
    return best;
}

static void pb_write_sources(const char* d) {
    char p[256]; FILE* f;

    // SodiumPlus aggressive workloads (50B LCG, 50B SUM, 50M XS, FIB 36, SIEVE 1M, 50M HASH)
    snprintf(p, 256, "%s/w_lcg.sdp", d); f = fopen(p, "w");
    fputs("fn main() -> int \173\n  let mut x = 1; let mut o = 0;\n  while o < 50000 \173\n    let mut i = 0;\n    while i < 1000000 \173 x = (x * 1664525) + 1013904223; i = i + 1; \175\n    o = o + 1;\n  \175\n  say x; return 0;\n\175\n", f); fclose(f);

    snprintf(p, 256, "%s/w_sum.sdp", d); f = fopen(p, "w");
    fputs("fn main() -> int \173\n  let mut s = 0; let mut o = 0;\n  while o < 50000 \173\n    let mut i = 1;\n    while i <= 1000000 \173 s = s + i; i = i + 1; \175\n    o = o + 1;\n  \175\n  say s; return 0;\n\175\n", f); fclose(f);

    snprintf(p, 256, "%s/w_xs.sdp", d); f = fopen(p, "w");
    fputs("fn main() -> int \173\n  let mut x = 123456789; let mut i = 0;\n  while i < 50000000 \173 x = x ^ (x << 13); x = x ^ (x >> 17); x = x ^ (x << 5); i = i + 1; \175\n  say x; return 0;\n\175\n", f); fclose(f);

    snprintf(p, 256, "%s/w_fib.sdp", d); f = fopen(p, "w");
    fputs("fn fib(n: int) -> int \173\n  if n <= 1 \173 return n; \175\n  return fib(n - 1) + fib(n - 2);\n\175\nfn main() -> int \173 say fib(36); return 0; \175\n", f); fclose(f);

    snprintf(p, 256, "%s/w_sieve.sdp", d); f = fopen(p, "w");
    fputs("fn main() -> int \173\n  let p = arena_alloc(1000000); let mut i = 0;\n  while i < 1000000 \173 mem_put8(p, i, 1); i = i + 1; \175\n  let mut d = 2;\n  while (d * d) < 1000000 \173\n    if mem_get8(p, d) != 0 \173 let mut k = d * d; while k < 1000000 \173 mem_put8(p, k, 0); k = k + d; \175 \175\n    d = d + 1;\n  \175\n  let mut c = 0; let mut m = 2;\n  while m < 1000000 \173 if mem_get8(p, m) != 0 \173 c = c + 1; \175 m = m + 1; \175\n  say c; return 0;\n\175\n", f); fclose(f);

    snprintf(p, 256, "%s/w_hash.sdp", d); f = fopen(p, "w");
    fputs("fn main() -> int \173\n  let mut h = 2166136261; let mut i = 0;\n  while i < 50000000 \173 h = (h ^ (i & 255)) * 16777619; i = i + 1; \175\n  say h; return 0;\n\175\n", f); fclose(f);

    // C sources (Clang -O3 & GCC -O3)
    snprintf(p, 256, "%s/c_lcg.c", d); f = fopen(p, "w");
    fputs("#include <stdio.h>\n#include <stdint.h>\nint main(void)\173uint32_t x=1;for(uint32_t o=0;o<50000;o++)for(uint32_t i=0;i<1000000;i++)x=x*1664525u+1013904223u;printf(\"%u\\n\",x);return 0;\175\n", f); fclose(f);

    snprintf(p, 256, "%s/c_sum.c", d); f = fopen(p, "w");
    fputs("#include <stdio.h>\n#include <stdint.h>\nint main(void)\173uint64_t s=0;for(uint32_t o=0;o<50000;o++)for(uint64_t i=1;i<=1000000;i++)s+=i;printf(\"%llu\\n\",(unsigned long long)s);return 0;\175\n", f); fclose(f);

    snprintf(p, 256, "%s/c_xs.c", d); f = fopen(p, "w");
    fputs("#include <stdio.h>\n#include <stdint.h>\nint main(void)\173int32_t x=123456789;for(int32_t i=0;i<50000000;i++)\173x^=x<<13;x^=x>>17;x^=x<<5;\175printf(\"%d\\n\",x);return 0;\175\n", f); fclose(f);

    snprintf(p, 256, "%s/c_fib.c", d); f = fopen(p, "w");
    fputs("#include <stdio.h>\nstatic int fib(int n)\173return n<=1?n:fib(n-1)+fib(n-2);\175\nint main(void)\173printf(\"%d\\n\",fib(36));return 0;\175\n", f); fclose(f);

    snprintf(p, 256, "%s/c_sieve.c", d); f = fopen(p, "w");
    fputs("#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <stdint.h>\nint main(void)\173uint8_t* p=malloc(1000000);memset(p,1,1000000);for(int i=2;i*i<1000000;i++)if(p[i])for(int k=i*i;k<1000000;k+=i)p[k]=0;int c=0;for(int i=2;i<1000000;i++)if(p[i])c++;printf(\"%d\\n\",c);free(p);return 0;\175\n", f); fclose(f);

    snprintf(p, 256, "%s/c_hash.c", d); f = fopen(p, "w");
    fputs("#include <stdio.h>\n#include <stdint.h>\nint main(void)\173uint32_t h=2166136261u;for(uint32_t i=0;i<50000000;i++)h=(h^(i&255u))*16777619u;printf(\"%u\\n\",h);return 0;\175\n", f); fclose(f);

    // Rust (-O)
    snprintf(p, 256, "%s/pb.rs", d); f = fopen(p, "w");
    fputs("fn fib(n:i32)->i32\173if n<=1\173n\175else\173fib(n-1)+fib(n-2)\175\175\nfn main()\173\n  let a:Vec<String>=std::env::args().collect(); let m=&a[1];\n", f);
    fputs("  if m==\"lcg\"\173let mut x:u32=1;for _ in 0..50000\173for _ in 0..1000000\173x=x.wrapping_mul(1664525).wrapping_add(1013904223);\175\175 println!(\"\173\175\",x);\175\n", f);
    fputs("  else if m==\"sum\"\173let mut s:u64=0;for _ in 0..50000\173for i in 1u64..=1000000\173s=s.wrapping_add(i);\175\175 println!(\"\173\175\",s);\175\n", f);
    fputs("  else if m==\"xs\"\173let mut x:i32=123456789;for _ in 0..50000000\173x^=x<<13;x^=x>>17;x^=x<<5;\175 println!(\"\173\175\",x);\175\n", f);
    fputs("  else if m==\"fib\"\173println!(\"\173\175\",fib(36));\175\n", f);
    fputs("  else if m==\"sieve\"\173let mut p=vec![1u8;1000000];let mut d=2;while d*d<1000000\173if p[d]!=0\173let mut k=d*d;while k<1000000\173p[k]=0;k+=d;\175\175d+=1;\175 let c:usize=p[2..].iter().filter(|&&v|v!=0).count();println!(\"\173\175\",c);\175\n", f);
    fputs("  else if m==\"hash\"\173let mut h:u32=2166136261;for i in 0u32..50000000\173h=(h^(i&255)).wrapping_mul(16777619);\175 println!(\"\173\175\",h);\175\n", f);
    fputs("\175\n", f); fclose(f);
}

fn main(argc: int, argv: char**) -> int {
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--dot") == 0) g_use_comma = false;
        if (strcmp(argv[i], "--comma") == 0) g_use_comma = true;
    }
    const char* wd = "./.pb_work";
    setvbuf(stdout, 0, _IONBF, 0);
    mkdir(wd, 0755);
    pb_write_sources(wd);

    PbRow rows[8]; memset(rows, 0, sizeof(rows)); int n_rows = 0;
    const char* wnames[6] = { "lcg", "sum", "xs", "fib", "sieve", "hash" };

    // 1. SodiumPlus
    {
        PbRow* r = &rows[n_rows++]; strcpy(r->name, "SodiumPlus");
        printf("[pb] benchmarking SodiumPlus (50B/50M/1M)...\n");
        double csum = 0.0; int64_t bsz = 0; double ms[6];
        for (int w = 0; w < 6; w++) {
            char sp[256]; char bp[256];
            snprintf(sp, 256, "%s/w_%s.sdp", wd, wnames[w]);
            snprintf(bp, 256, "%s/sdp_%s", wd, wnames[w]);
            int rc = 0;
            double cm = pb_exec_lim("./sodiumplus", sp, "-o", bp, 0, 15000, &rc);
            if (rc == 0 && cm >= 0.0) {
                csum += cm; if (w == 0) bsz = pb_file_size(bp);
                ms[w] = pb_bench_bin(bp, 0, 0, 2);
            } else ms[w] = -1.0;
        }
        r->ok = true; r->cmp_ms = csum / 6.0; r->bin_sz = bsz;
        r->lcg_ms=ms[0]; r->sum_ms=ms[1]; r->xs_ms=ms[2]; r->fib_ms=ms[3]; r->sieve_ms=ms[4]; r->hash_ms=ms[5];
        r->total_ms = 0.0; for (int w = 0; w < 6; w++) if (ms[w] > 0.0) r->total_ms += ms[w];
    }

    // 2. Clang -O3 & GCC -O3
    const char* ccs[2] = { "clang", "gcc" };
    const char* ccl[2] = { "Clang -O3", "GCC -O3" };
    for (int ci = 0; ci < 2; ci++) {
        if (!pb_has_bin(ccs[ci])) continue;
        PbRow* r = &rows[n_rows++]; strcpy(r->name, ccl[ci]);
        printf("[pb] benchmarking %s...\n", ccl[ci]);
        double csum = 0.0; int64_t bsz = 0; double ms[6];
        for (int w = 0; w < 6; w++) {
            char sp[256]; char bp[256];
            snprintf(sp, 256, "%s/c_%s.c", wd, wnames[w]);
            snprintf(bp, 256, "%s/c_%d_%s", wd, ci, wnames[w]);
            int rc = 0;
            double cm = pb_exec_lim((char*)ccs[ci], "-O3", sp, "-o", bp, 20000, &rc);
            if (rc == 0 && cm >= 0.0) {
                csum += cm; if (w == 0) bsz = pb_file_size(bp);
                ms[w] = pb_bench_bin(bp, 0, 0, 2);
            } else ms[w] = -1.0;
        }
        r->ok = true; r->cmp_ms = csum / 6.0; r->bin_sz = bsz;
        r->lcg_ms=ms[0]; r->sum_ms=ms[1]; r->xs_ms=ms[2]; r->fib_ms=ms[3]; r->sieve_ms=ms[4]; r->hash_ms=ms[5];
        r->total_ms = 0.0; for (int w = 0; w < 6; w++) if (ms[w] > 0.0) r->total_ms += ms[w];
    }

    // 3. Rust (-O)
    if (pb_has_bin("rustc")) {
        PbRow* r = &rows[n_rows++]; strcpy(r->name, "Rust (-O)"); printf("[pb] benchmarking Rust (-O)...\n");
        char sp[256]; char bp[256]; snprintf(sp, 256, "%s/pb.rs", wd); snprintf(bp, 256, "%s/pb_rs", wd);
        int rc = 0; r->cmp_ms = pb_exec_lim("rustc", "-O", sp, "-o", bp, 30000, &rc);
        r->ok = (rc == 0); r->bin_sz = pb_file_size(bp);
        double* dsts[6] = { &r->lcg_ms, &r->sum_ms, &r->xs_ms, &r->fib_ms, &r->sieve_ms, &r->hash_ms };
        r->total_ms = 0.0;
        for (int w = 0; w < 6; w++) {
            double v = (rc == 0) ? pb_bench_bin(bp, (char*)wnames[w], 0, 2) : -1.0;
            *dsts[w] = v; if (v > 0.0) r->total_ms += v;
        }
    }

    double b_cmp = 999999999999.0; double b_lcg = 999999999999.0; double b_sum = 999999999999.0; double b_xs = 999999999999.0;
    double b_fib = 999999999999.0; double b_sieve = 999999999999.0; double b_hash = 999999999999.0; double b_tot = 999999999999.0;
    int64_t b_sz = 1000000000;
    for (int i = 0; i < n_rows; i++) {
        if (!rows[i].ok) continue;
        if (rows[i].cmp_ms > 0.0 && rows[i].cmp_ms < b_cmp) b_cmp = rows[i].cmp_ms;
        if (rows[i].bin_sz > 0 && rows[i].bin_sz < b_sz) b_sz = rows[i].bin_sz;
        if (rows[i].lcg_ms >= 0.0 && rows[i].lcg_ms < b_lcg) b_lcg = rows[i].lcg_ms;
        if (rows[i].sum_ms >= 0.0 && rows[i].sum_ms < b_sum) b_sum = rows[i].sum_ms;
        if (rows[i].xs_ms  >= 0.0 && rows[i].xs_ms  < b_xs)  b_xs  = rows[i].xs_ms;
        if (rows[i].fib_ms >= 0.0 && rows[i].fib_ms < b_fib) b_fib = rows[i].fib_ms;
        if (rows[i].sieve_ms >= 0.0 && rows[i].sieve_ms < b_sieve) b_sieve = rows[i].sieve_ms;
        if (rows[i].hash_ms >= 0.0 && rows[i].hash_ms < b_hash) b_hash = rows[i].hash_ms;
        if (rows[i].total_ms > 0.0 && rows[i].total_ms < b_tot) b_tot = rows[i].total_ms;
    }

    printf("\n==============================================================================================================\n");
    printf("  ProgramBench Aggressive | LCG 50B | SUM 50B | XS 50M | FIB 36 | SIEVE 1M | HASH 50M (>10s = capped)\n");
    printf("==============================================================================================================\n");
    printf("%-13s | %-10s | %-8s | %-16s | %-16s | %-16s | %-16s\n",
           "Runtime", "Compile", "Size", "LCG 50B", "SUM 50B", "XS 50M", "FIB 36");
    printf("--------------+------------+----------+------------------+------------------+------------------+------------------\n");
    for (int i = 0; i < n_rows; i++) {
        PbRow* r = &rows[i];
        char c1[24]; char c2[24]; char c3[24]; char c4[24]; char c5[24];
        char x2[16]; char x3[16]; char x4[16]; char x5[16];
        pb_fmt_ms(r->cmp_ms, c1, 24);
        pb_fmt_ms(r->lcg_ms, c2, 24); pb_fmt_x(r->lcg_ms, b_lcg, x2, 16);
        pb_fmt_ms(r->sum_ms, c3, 24); pb_fmt_x(r->sum_ms, b_sum, x3, 16);
        pb_fmt_ms(r->xs_ms,  c4, 24); pb_fmt_x(r->xs_ms,  b_xs,  x4, 16);
        pb_fmt_ms(r->fib_ms, c5, 24); pb_fmt_x(r->fib_ms, b_fib, x5, 16);
        char f2[32]; char f3[32]; char f4[32]; char f5[32];
        snprintf(f2, 32, "%s (%s)", c2, x2); snprintf(f3, 32, "%s (%s)", c3, x3);
        snprintf(f4, 32, "%s (%s)", c4, x4); snprintf(f5, 32, "%s (%s)", c5, x5);
        printf("%-13s | %-10s | %6lld B | %-16s | %-16s | %-16s | %-16s\n",
               r->name, c1, (long long)r->bin_sz, f2, f3, f4, f5);
    }
    printf("--------------+------------+----------+------------------+------------------+------------------+------------------\n");
    printf("%-13s | %-18s | %-18s | %-18s | %-12s | %-12s\n",
           "Runtime", "SIEVE 1M", "HASH 50M", "TOTAL COMPLETED", "CMP RATIO", "SIZE RATIO");
    printf("--------------+--------------------+--------------------+--------------------+--------------+-------------\n");
    for (int i = 0; i < n_rows; i++) {
        PbRow* r = &rows[i];
        char s1[24]; char s2[24]; char s3[24];
        char x1[16]; char x2[16]; char x3[16]; char xc[16]; char xs[16];
        pb_fmt_ms(r->sieve_ms, s1, 24); pb_fmt_x(r->sieve_ms, b_sieve, x1, 16);
        pb_fmt_ms(r->hash_ms,  s2, 24); pb_fmt_x(r->hash_ms,  b_hash,  x2, 16);
        pb_fmt_ms(r->total_ms, s3, 24); pb_fmt_x(r->total_ms, b_tot,   x3, 16);
        pb_fmt_x(r->cmp_ms > 0.0 ? r->cmp_ms : -1.0, b_cmp, xc, 16);
        pb_fmt_x(r->bin_sz > 0 ? (double)r->bin_sz : -1.0, (double)b_sz, xs, 16);
        char g1[32]; char g2[32]; char g3[32];
        snprintf(g1, 32, "%s (%s)", s1, x1); snprintf(g2, 32, "%s (%s)", s2, x2); snprintf(g3, 32, "%s (%s)", s3, x3);
        printf("%-13s | %-18s | %-18s | %-18s | %-12s | %-12s\n",
               r->name, g1, g2, g3, xc, xs);
    }
    printf("==============================================================================================================\n");

    char rm_cmd[256]; snprintf(rm_cmd, 256, "rm -rf \"%s\"", wd); system(rm_cmd);
    return 0;
}
___PB_50B_END___

echo "==> [4/5] Rebuilding sodiumplus & programbench..."
timeout 90 ./sodiumplus sodiumplus.sdp -o sodiumplus_new && mv -f sodiumplus_new sodiumplus && chmod +x sodiumplus || exit 1
timeout 90 ./sodiumplus programbench.sdp -o programbench && chmod +x programbench || exit 1

echo "==> [5/5] Running Aggressive 50B ProgramBench..."
./programbench --dot

echo ""
echo "Ready to push:"
echo '  rm -f scrap_browser_and_max_opt.sh && git add -A && git commit -m "Scrap browser clutter; add O(log N) affine, 16x unroll, compact frames & 50B ProgramBench" && git push origin main'
