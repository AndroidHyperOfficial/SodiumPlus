# SodiumPlus

SodiumPlus is one of PROBABLY fastest programming language exists 

## FEATURES:
support kinda almost every architectures and FOR RETRO GAMERS THE MOTOROLA 68K IS SUPPORTED TOO!!

**secureweb**:the very secure feature that's more secure than tls 1.3/1.2 and https and ssl and etc

**WEBSOD**:the best alternative to html/css and good old adobe flash which it doesnt exists anymore

**code syntax**:it's techincally easier than python 

**SodiumPlus status**:well it's expermintal so do expect some bugs

**SPM**:the package manager for sodiumplus it makes importing easier :3 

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
