# SodiumPlus Tutorial

Learn how to write, compile, package, cross-compile, and render WebSod apps in SodiumPlus.

## 1. Hello World (Implicit Main)

Create `hello.sdp`:

```sdp
say "Hello from SodiumPlus!";
```

Compile and run:

```sh
./sodiumplus hello.sdp -o hello
./hello
```

## 2. Explicit `main`, Variables, and Types

```sdp
fn main() -> int {
    let x = 10;
    let mut total = 0;
    let mut i = 1;
    while i <= x {
        total = total + i;
        i = i + 1;
    }
    say total;
    return 0;
}
```

## 3. Functions, Conditionals, and Loops

```sdp
fn add(a: int, b: int) -> int {
    return a + b;
}

fn fib(n: int) -> int {
    if n <= 1 { return n; }
    return fib(n - 1) + fib(n - 2);
}

fn main() -> int {
    say add(20, 22);
    for k in 0..8 {
        say fib(k);
    }
    return 0;
}
```

## 4. Fast Memory & Arrays

`arena_alloc` gives zero-overhead bump-allocated memory:

```sdp
fn main() -> int {
    let buf = arena_alloc(64);
    mem_put8(buf, 0, 42);
    say mem_get8(buf, 0);
    return 0;
}
```

## 5. Third-Party Packages with SPM

Create a project and manage dependencies via `spm.toml` and `spm.lock`:

```sh
./sodiumplus spm init my_app
cd my_app
../sodiumplus spm add mylib https://github.com/user/mylib.git
../sodiumplus spm install
../sodiumplus spm list
../sodiumplus spm update
```

Then import it inside your `.sdp` file:

```sdp
import mylib;
```

## 6. Cross-Platform OS & Architecture Targets

```sh
./sodiumplus hello.sdp -o hello_arm64   --arch arm64   --os linux
./sodiumplus hello.sdp -o hello_bsd     --arch x64     --os freebsd
./sodiumplus hello.sdp -o hello_obsd    --arch arm64   --os openbsd
./sodiumplus hello.sdp -o hello_mac     --arch arm64   --os macos
./sodiumplus hello.sdp -o hello_amiga   --arch m68k    --os amigaos
./sodiumplus hello.sdp -o hello.exe                    --os windows
./sodiumplus hello.sdp -o hello.apk                    --os android
```

*(macOS binaries need ad-hoc signing on macOS with `codesign -s - hello_mac`.)*

## 7. WebSod Apps, Resolutions (128x128 to 16K), and Graphics APIs

Convert HTML-lite markup into an encrypted `.wsod` container (AES-256-GCM default) and render it:

```sh
./sodiumplus websod resolutions
./sodiumplus websod gfx-info
./sodiumplus websod html2wsod page.html page.wsod
./sodiumplus websod render-hd page.wsod <hex-key> --res 1080p --gfx soft --ppm out.ppm
./sodiumplus websod render-hd page.wsod <hex-key> --res 16k   --gfx soft --dry-run
```

Optional native window / GPU backends when rebuilding SodiumPlus:
- SDL2 window: `-DWSOD_USE_SDL2 -lSDL2`
- Android SurfaceView: `-DWSOD_USE_ANW -landroid` (generate bridge: `./sodiumplus websod gen-android android_surface`)
- OpenGL / GLES2: `-DWSOD_USE_GL -lGL` (or `-lGLESv2`)
- Vulkan: `-DWSOD_USE_VULKAN -ldl`
- 3dfx Glide: `-DWSOD_USE_GLIDE -lglide2x`

## 8. Useful Tools

```sh
./sodiumplus fmt hello.sdp
./sodiumplus doc websod.sdp
./sodiumplus disasm ./hello
./sodiumplus websod selftest
./sodiumplus websod sandbox-test
```
