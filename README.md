# SodiumPlus

Self-hosted native compiler and toolchain written in `.sdp`. Generates static ELF32/ELF64, Windows PE32+, Android APK, and bare-metal flat binaries without LLVM, Clang, GCC, or an external linker on the native backend path.

Includes **WebSod (`.wsod`)**: a typed binary UI AST, gas-metered bytecode sandbox, terminal/PPM renderer, and authenticated-encrypted container designed as an alternative to HTML, CSS, JavaScript, and WebAssembly.

---

## Build

```sh
clang -O3 -Wno-everything bootstrap.c -pthread -lm -o sodiumplus
./sodiumplus sodiumplus.sdp -o sodiumplus_new
mv -f sodiumplus_new sodiumplus
```

If `clang` is unavailable, use `gcc -O3 -w bootstrap.c -pthread -lm -o sodiumplus` for Stage 1.

Optional tools:

```sh
./sodiumplus sdp_pure.sdp -o sdp_pure
./sodiumplus programbench.sdp -o programbench
```

---

## Commands

| Command | Description |
| :--- | :--- |
| `sodiumplus <file.sdp> [-o out] [--arch <t>]` | Compile to native binary (`arm64`, `armv7`, `armv6`, `x64`, `x86`, `riscv64`, `riscv32`, `ppc64`, `ppc32`, `m68k`) |
| `sodiumplus build` | Build `src/main.sdp` (or `main.sdp`) into `build/app` |
| `sodiumplus run [file.sdp]` | Compile and execute |
| `sodiumplus check <file.sdp>` | Syntax check |
| `sodiumplus test [file.sdp]` | Compile and run `test` blocks |
| `sodiumplus bench <file.sdp>` | Measure compile time, runtime, and binary size |
| `sodiumplus fmt <file.sdp>` | Normalize tabs, CRLF, and trailing whitespace |
| `sodiumplus doc <file.sdp>` | Print Markdown API list for `fn`, `struct`, and `enum` |
| `sodiumplus disasm <binary>` | Print binary size and `objdump` disassembly |
| `sodiumplus clean` | Remove `build/`, `.pb_work/`, `*.bak`, `*.nvmc` |
| `sodiumplus init <name>` | Scaffold a new project |
| `sodiumplus add <git-url>` | Clone a dependency into `deps/` |
| `sodiumplus edit <file.sdp>` | Terminal editor |
| `sodiumplus repl` | Interactive REPL |
| `sodiumplus win64 <file.sdp> [out.exe]` | Emit Windows PE32+ executable |
| `sodiumplus apk <file.sdp> [out.apk]` | Emit Android APK |
| `sodiumplus --flat <in.sdp> <out.bin>` | Emit bare-metal ARM32 flat binary |
| `sodiumplus websod <cmd>` | `selftest`, `sandbox-test`, `demo [out]`, `demo-app [out]`, `inspect <f>`, `verify <f> <hexkey>`, `run <f> <hexkey> [--gas N] [--ppm out.ppm]` |
| `sodiumplus version` | Print version and host architecture |

---

## WebSod (`.wsod`)

Replaces text-parsed HTML/CSS/JS/WASM with a single authenticated binary container:

- **Typed binary UI AST:** `BOX`, `FLEX`, `GRID`, `TEXT`, `BUTTON`, `INPUT`, `CANVAS`, `STYLE`, plus `CODE` (TLV node `9`)
- **App Shell & Renderer:** ASCII layout renderer + `64x32` RGB P6 `.ppm` framebuffer export
- **Bytecode Sandbox:** Gas-metered interpreter, bounds-checked `regs[64]`/`mem[1024]`, div-by-zero safe, zero raw pointers or syscalls, deny-by-default capability bitmask (`NET`, `STORAGE`, `FS_READ`, `FS_WRITE`, `CRYPTO`, `CANVAS`, `AUDIO`)
- **Encryption:** 36-byte header authenticated as GCM AAD, `/dev/urandom` nonces/keys, `0644` file mode

### Cipher Suites

FIPS-197 AES defines 128-, 192-, and 256-bit keys (128-bit block). Higher tiers compose audited primitives rather than inventing non-standard block ciphers:

| ID | Suite | Notes |
| :--- | :--- | :--- |
| `0x01` | `AES-128-GCM` | Legacy compatibility only (emits warning) |
| `0x02` | `AES-256-GCM` | **Default** (FIPS-197 AEAD) |
| `0x03` | `WSOD-EXT-512` | Dual-cipher cascade: `ChaCha20` + `AES-256-GCM` (512-bit independent key material) |
| `0x04` | `WSOD-EXT-1024` | `WSOD-EXT-512` + reserved `ML-KEM-1024` (FIPS-203) envelope slot |

```sh
./sodiumplus websod selftest
./sodiumplus websod sandbox-test
./sodiumplus websod demo-app app.wsod
./sodiumplus websod inspect app.wsod
./sodiumplus websod run app.wsod <hex-key> --ppm frame.ppm
```

---

## Files

| File | Role |
| :--- | :--- |
| `sodiumplus.sdp` | CLI driver, lexer, module loader, formatter, doc generator, REPL, TUI editor |
| `sdp_std.sdp` | Standard library (`String`, `IntList`, `StringList`, `Map`, `Result`, `Arena`, `ByteBuf`, `Channel`, file/env/rng helpers) |
| `sdp_native_backend.sdp` | Direct ARM64 and x86_64 native codegen |
| `sdp_arm32.sdp` | ARMv7 / ARMv6 ELF32 & bare-metal flat binary backend |
| `sdp_pure.sdp` | Self-hosting driver with full multi-function IR lowering (`p_lower_ir_all`) |
| `sdp_multipass_ir.sdp` | 3-address IR, optimization passes, linear-scan register allocator |
| `sdp_ppc32.sdp` / `sdp_m68k.sdp` | Big-endian ELF32 IR backends |
| `sdp_x86.sdp` / `sdp_ppc64.sdp` / `sdp_riscv.sdp` | x86, PPC64LE, and RISC-V backends |
| `sdp_cross.sdp` | Windows PE32+ and Android APK emitters |
| `nativevm.sdp` / `nativevm_turbo.sdp` | Register-promoted VM and JIT runtime |
| `websod.sdp` | WebSod container, AES-128/256-GCM, ChaCha20 cascade, inspect/verify |
| `websod_runtime.sdp` | WebSod UI renderer, P6 PPM framebuffer export, bytecode sandbox |
| `programbench.sdp` | Benchmark suite |

---

## License

GPL-3.0
