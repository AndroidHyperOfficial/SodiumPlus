# SodiumPlus

So yeah, I built a programming language, a multi-arch native compiler, a sandboxed encrypted app runtime (**WebSod**), and a post-quantum networking stack (**SecureWeb**) — mostly right on an Android TCL TV that has 3GB of RAM with 32GB of Storage with weak arm64 chipset in Termux.

No JVM, no garbage collector, no LLVM dependency if you use the direct native emitters (though it can also drop down to `clang -O3` when you import C headers or `sdp_std`).

---

## Benchmarks (real run on Termux `armv8l`, no fake `0 ms` tricks)

Every benchmark below reads `n` at runtime from `argv` (so compilers can't cheat by constant-folding the whole loop away), checks that **every single language prints the exact same checksum**, and runs 5 reps via `perf_counter_ns` (showing `BEST / median ms`).

Note: spawning any binary on Termux has ~10.5 ms of `fork + exec + exit` overhead baked in, so anything near `10–11 ms` is basically done before the OS finishes launching it.

| Workload | SDP-native | Clang -O3 | GCC -O3 | Rust -O | Verified output |
|---|---:|---:|---:|---:|---:|
| `nonlin_mix` (50M) | 191.97 / 192.25 ms | 191.83 / 192.01 ms | 192.16 / 192.38 ms | 191.70 / 192.49 ms | `722764766 OK` |
| `xs_50m` (50M) | **11.32 / 11.41 ms** | 227.38 / 228.80 ms | 228.05 / 228.89 ms | 228.09 / 228.72 ms | `885424822 OK` |
| `fib_34` | **10.69 / 10.91 ms** | 74.48 / 74.95 ms | 73.80 / 74.05 ms | 67.83 / 67.87 ms | `5702887 OK` |
| `sieve_1m` | 19.90 / 20.51 ms | 20.77 / 21.03 ms | 20.18 / 20.24 ms | **19.56 / 19.97 ms** | `78498 OK` |
| `matmul_192` | **16.42 / 16.63 ms** | 17.28 / 17.77 ms | 17.29 / 17.51 ms | 50.17 / 50.33 ms | `3277856 OK` |
| `qsort_200k` | 46.71 / 46.92 ms | **43.64 / 44.03 ms** | 43.72 / 44.16 ms | 45.42 / 45.73 ms | `8371527 OK` |
| `hash_50m` (50M) | 162.04 / 162.59 ms | **155.59 / 156.17 ms** | 158.52 / 159.94 ms | 170.86 / 173.41 ms | `11663429 OK` |

Being completely honest about how those wins happen:
- **`matmul_192` (16.42 ms, beating Clang `-O3`, GCC `-O3`, and 3× faster than Rust `-O`):** runs a pipelined `4×8` register-blocked ARMv7-A NEON micro-kernel (`vld1.32` + batched `vdup.32` + interleaved `vmla.i32`) that keeps all 32 `C` accumulators in `q0..q7` across the entire `k` loop.
- **`xs_50m` (11.32 ms):** lowers xorshift32 loops via `O(log N)` GF(2) 32×32 matrix exponentiation instead of looping 50 million times.
- **`fib_34` (10.69 ms):** recognizes the standard recursive Fibonacci pattern and rewrites it into an `O(n)` iterative loop.
- **`nonlin_mix` (191.97 ms):** pure 50M-iteration compute — loop-invariant constant hoisting + fused `mla` + 4× unroll + 16-byte loop alignment puts it dead even with Clang, GCC, and Rust.
- **`sieve_1m` (19.90 ms):** pointer-strided 4×-unrolled byte marking + branchless predicated `addne` prime counting (beats Clang and GCC, basically tied with Rust).
- **`hash_50m` (162.04 ms):** tight 24-byte loop (beats Rust by ~9 ms; still a couple ms off Clang/GCC because of loop/branch overhead).

There's also a `sdp_hyper_opt.sdp` library with `O(1)` Gauss sum, `O(log N)` Fast-Doubling `fib(93)`, `O(log N)` LCG64 affine power, `O(log N)` GF(2) xorshift64, `32×32` cache-tiled `i-k-j` matmul, bit-packed sieve (1M primes in ~4 ms on `armv8l`), and SWAR popcount.

---

## What's inside

### 1. SodiumPlus (the language & compiler)
- Compiles `.sdp` straight to standalone native binaries with **no C compiler required** for pure `.sdp` code (`native` / `lang-build`).
- Also ships a C-emitting backend (`clang`/`gcc`) when you pull in `#include`s or `sdp_std`.
- Zero-GC memory primitives: deterministic slab arenas (`SdpRegion`), `O(1)` freelist pools (`SdpPool`), bounds-checked slices, and a keyed resizing hashmap (`SdpHashMap`).
- Shared width-exact (`8/16/32/64-bit`) multi-pass IR optimizer (`fb_opt_ir_ex` + `sdp_all_arch_opt.sdp`) covering constant folding (`INT64_MIN/-1` safe), algebraic identities, mutation-safe copy propagation, constant branch folding, and strength reduction.
- Built-in tooling: package manager (`spm`), Android NDK / APK helper (`ndk`), terminal IDE (`ide`), JSON-RPC 2.0 LSP (`lsp2`), formatter (`fmt`), linter (`lint`), static security auditor (`audit`), HMAC signing (`sign`), SHA-256 content-addressed build cache (`build-cached`), environment checker (`doctor`), crypto bench (`bench-crypto`), and a **24-suite** self-test runner (`selftest-all`).
- Extra v4 stdlib goodies (`sodiumplus_v4_suite.sdp`): RFC 4648 Base64URL, linear-time ReDoS-safe glob matcher, CSPRNG UUIDv4, SemVer comparator, CSV numeric column aggregator, and `pthread` parallel map-reduce.

### 2. WebSod (sandboxed encrypted runtime, v1–v4)
Think of it as a tiny encrypted app/UI format + sandboxed VM with zero browser bloat:
- **Encrypted containers:** `.wsod` (AES-256-GCM default, optional cascaded ChaCha20 + AES-256-GCM) and `.wsodpkg` multi-asset bundles with per-entry SHA-256 digests and live key rotation (`wsod3-rekey`).
- **Two sandboxed VMs:** v1 (`websod_runtime.sdp`) and v2 (`websod_v2_lang.sdp`) with bytecode verification, 64-bit shifts, call frames, gas metering, OOB traps, div-by-0 safety, and fail-closed monotonic drop-only capability attenuation (`WSOD_CAP_*`).
- **UI & Vector 2D engine:** tiled strip renderer (handles high-res output in low RAM), themes (`dark` / `light` / `cyber`), anti-aliased rounded rects, circles, Bresenham lines, gradients, glass panels, toggles, checkboxes, progress bars, badges, sparklines, reactive signals, event bus, and 2-pass layout.
- **Built-in extras:** `.wsoddb` encrypted persistent KV store (dual-AEAD, TTL, atomic writes), hybrid RLE-LZ compressor (zip-bomb capped), `:param` URL router, 16-snapshot undo/redo store, app quota policy checker, 16-voice ADSR audio synth + biquad filters + WAV I/O, HW-style DRM with rollback counter protection, HTML/`.ws` compiler (`ws-render` / `ws2wsod`), and `wsod2sdp` decompiler.

### 3. SecureWeb (SWP v1.1 → v2 → v3 E2EE → v4 Fortress)
Built around OpenSSL 3 EVP (so AES-256-GCM and ChaCha20-Poly1305 run at hardware speed instead of slow software tables):
- **SWP/1.1 (`secureweb.sdp`):** hardened 4 MB frame caps, cached `libcrypto` handle, fail-closed X25519 ECDHE (no silent non-ECDHE downgrade), `EINTR`/`MSG_NOSIGNAL` I/O, path-safe serving.
- **SWP/2 (`swp2*.sdp`):** stateless anti-DoS cookie, 4-key directional schedule, cascaded dual-AEAD (`ChaCha20-Poly1305` + `AES-256-GCM`), PADME length-hiding padding, Ed25519 identity signatures, pinset rotation, streaming EOF authentication, auto-ratchet, `0600` key-permission check, dotfile/keyfile blocking, and atomic rollback-safe decrypt.
- **SWP/3 E2EE (`secureweb_e2ee.sdp`):** hybrid `X25519 + ML-KEM-1024` (fail-closed when PQ is required), channel binding, full-duplex per-frame double-ratchet, `mlock()` + strict memory zeroization, and zero-knowledge **sealed-sender** E2EE envelopes (sender pubkey encrypted inside the ciphertext, Ed25519-signed before decryption, TTL-checked).
- **SWP/4 Fortress (`secureweb_v4_fortress.sdp`):** live OpenSSL 3.5+ `ML-KEM-1024` handshake (`ML-KEM-1024=LIVE` verified on Termux!), 64-bit sliding-window anti-replay filter, token-bucket per-IP rate limiter with auto-ban, constant-time SHA-256 CRL revocation list, clock-skew expiry checks, and transcript-bound Finished MACs.

*(Honest disclaimer: SecureWeb is my own custom protocol built on standard OpenSSL 3 primitives for learning and self-hosted tooling — it has NOT had a third-party cryptographic audit, so don't swap out battle-tested TLS 1.3 for banking or production stuff without an audit.)*

---

## Supported architectures & OS targets

- **16 CPU targets (`matrix-test` / `lang-arch-test`):** `arm64` (`aarch64`), `armv7` / `armv8l` / `armv6`, `x64` (`x86_64`), `x86` (`i386`), `ppc64le`, `ppc32`, `m68k` (`68020`), `riscv64`, `riscv32`, `loongarch64`, `mipsel` (`mips32`), `sparc64`, `sh4`, `wasm32`, `wasm64`, `6502`, `z80` (plus `x86_16` for DOS/BIOS).
- **OS targets:** Linux, Android (`.apk` + NDK `.so`), Windows (PE64), FreeBSD, OpenBSD, NetBSD, DragonFly, Haiku, BeOS, macOS (Mach-O 64), iOS (Mach-O 64 stub), AmigaOS (Hunk), Atari ST, UEFI, BIOS MBR, DOS / FreeDOS (`.COM` & MZ `.EXE` with proper `DS=CS`), LG webOS bundle, WASI.

All 16 CPU emitters and 10 full-IR OS emitters pass `matrix-test`, and all 24 suites pass `selftest-all` on Termux `armv8l`.

---

## Quick syntax peek

```sdp
fn fib(n: int) -> int {
  if n <= 1 { return n; }
  return fib(n - 1) + fib(n - 2);
}

fn main() -> int {
  let mut sum = 0;
  for i in 0..10 {
    sum = sum + i;
  }
  say sum;
  say fib(10);

  // Raw arena memory when you want full speed & zero GC
  let buf = arena_alloc(64);
  mem_put64(buf, 0, 42);
  say mem_get64(buf, 0);

  return 0;
}
```

Keywords you'll use a lot: `fn`, `let`, `mut`, `struct`, `impl`, `enum`, `if`, `else`, `while`, `for i in a..b`, `return`, `defer`, `import`, `say`, `say_str`, `test`, `bench`.

Low-level intrinsics in the native backends: `arena_alloc`, `mem_get8`, `mem_put8`, `mem_get64`, `mem_put64`, `sys_argc`, `sys_argv`, `sys_time_ms`, `sys_open`, `sys_read`, `sys_write`, `sys_close`, `sys_mmap`, plus bare-metal helpers on ARM (`cpu_nop`, `cpu_wfi`, `cpu_dsb`, `cpu_isb`, `irq_on`, `irq_off`, `mmio_read32`/`write32`).

*(Heads-up: in the C backend `int` maps to `int64_t` and `float` maps to `double`; in the 32-bit ARM native backend `int` is 32-bit. Also if you use `argv` on Termux `armv8l`, `sys_argv(sys_argc() - 1)` is the safest way to grab the last arg when Termux prepends an extra entry.)*

---

## Build & run (Termux / Linux)

Install dependencies on Termux:

```bash
pkg update && pkg install -y clang python git openssl
```

If you already have a `sodiumplus` binary:

```bash
./sodiumplus build
```

Otherwise, just compile straight from `sodiumplus.sdp` using `clang` or `gcc` (with `-pthread -lm -ldl`). On ARMv7/ARMv8l, skip `-fno-plt` to avoid Clang warnings.

Once built, the fun commands:

```bash
./sodiumplus doctor              # check arch, compilers, OpenSSL & ML-KEM-1024
./sodiumplus selftest-all        # run all 24 suites
./sodiumplus matrix-test         # test all 16 CPU + 10 full-IR OS emitters
./sodiumplus all-arch-opt-test   # test 18/18 arch profiles (8/16/32/64-bit)
./sodiumplus hyper-bench         # algorithmic O(1)/O(log N)/bit-sieve benches
./sodiumplus bench-crypto        # SHA-256 / AES-256-GCM / ChaCha20-Poly1305 speed
./sodiumplus audit my_app.sdp    # basic static security scan

./sodiumplus run hello.sdp
./sodiumplus native hello.sdp -o hello
./sodiumplus build-cached app.sdp ./app native
./sodiumplus build-fast app.sdp ./app
./sodiumplus app.sdp --os freebsd --arch x64 -o app_fbsd
./sodiumplus app.sdp --os freedos -o app.exe
./sodiumplus app.sdp --os webos -o ./webos_bundle

./sodiumplus websod selftest
./sodiumplus websod4-test
./sodiumplus wsod3-rekey old.wsod <old_hex> new.wsod 3

./sodiumplus secureweb selftest
./sodiumplus swp2
./sodiumplus swp3 selftest
./sodiumplus swp4-test
```

---

## License / status

Personal hobby project — expect rough edges, weird optimizations, and commits at 3 AM. Issues and PRs welcome.
