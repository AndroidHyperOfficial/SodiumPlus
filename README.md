# SodiumPlus

Self-hosted native compiler, **SPM** package manager, and **WebSod (`.wsod`)** runtime written in `.sdp`.

- **Targets:** Linux, FreeBSD, OpenBSD, macOS (Mach-O 64), AmigaOS (m68k Hunk), Windows (PE32+), Android (APK)
- **Architectures:** `arm64`, `armv7`, `armv6`, `x64`, `x86`, `riscv64`, `riscv32`, `ppc64`, `ppc32`, `m68k`
- **WebSod:** Encrypted binary UI AST (`AES-256-GCM` default, `AES-128-GCM` legacy, `WSOD-EXT-512` ChaCha20+AES-256 cascade, `WSOD-EXT-1024` PQ slot), gas-metered bytecode sandbox, tiled renderer from `128x128` to **`16k` (`15360x8640`)**, and adapters for Software, SDL2, Android SurfaceView, OpenGL/GLES2, Vulkan, and 3dfx Glide
- **Built-in Android NDK / JNI 1.6:** Zero-header `JNIEnv` vtable helpers, `dlopen` `liblog.so`/`libandroid.so` `SurfaceView` blit, `sodiumplus ndk selftest|info|new-app|build-so`
- **SPM:** Manifest (`spm.toml`), lockfile (`spm.lock`), safe `fork`/`execvp` cloning into `spm_modules/`
- **Learn:** See [`TUTORIAL.md`](TUTORIAL.md)

## Quick Build

```sh
clang -O3 -Wno-everything bootstrap.c -pthread -lm -o sodiumplus
./sodiumplus sodiumplus.sdp -o sodiumplus_new
mv -f sodiumplus_new sodiumplus
```

*(Use `gcc -O3 -w` if `clang` is not installed.)*

## Key Commands

```sh
./sodiumplus hello.sdp -o hello
./sodiumplus hello.sdp -o hello_bsd --os freebsd --arch x64
./sodiumplus spm init my_app
./sodiumplus websod selftest
./sodiumplus websod sandbox-test
./sodiumplus websod resolutions
./sodiumplus websod gfx-info
./sodiumplus websod html2wsod page.html page.wsod
./sodiumplus websod render-hd page.wsod <hex-key> --res 1080p --ppm frame.ppm
```

## Resolution Support

`128x128`, `256x256`, `512x512`, `1024x1024`, `720p`, `1080p`, `1440p`, `4k`, `5k`, `8k`, `16k` (plus custom `WxH`). Uses 64-row tiled streaming so even `16k` (`15360x8640`) renders in **3.75 MB** strip RAM.

## License

**GPL-3.0 with Runtime Exception** (`LICENSE` + `LICENSE-EXCEPTION`): modifications to SodiumPlus itself stay GPL-3.0, while **any app, binary, APK, or `.wsod` package you build with SodiumPlus or WebSod can remain proprietary, closed-source, or under any license you choose.**
