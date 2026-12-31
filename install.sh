#!/bin/sh
set -eu

if [ "${1:-}" = "--uninstall" ]; then
    BIN_DIR="${PREFIX:-/usr/local}/bin"
    if [ ! -w "$BIN_DIR" ] && [ -d "$HOME/.local/bin" ]; then BIN_DIR="$HOME/.local/bin"; fi
    rm -f "$BIN_DIR/sodiumplus" "$BIN_DIR/sdp_pure"
    rm -rf "$HOME/sodiumplus-compiler"
    echo "[OK] Uninstalled sodiumplus from $BIN_DIR and removed $HOME/sodiumplus-compiler"
    exit 0
fi

# Resolve repo root (folder containing install.sh / sodiumplus.sdp)
if [ ! -f "./sodiumplus.sdp" ]; then
    echo "[ERROR] Run ./install.sh from the SodiumPlus root directory (pwd: $(pwd))." >&2
    exit 1
fi

# Choose install bin directory (Termux uses $PREFIX/bin automatically)
if [ -n "${PREFIX:-}" ] && [ -d "$PREFIX/bin" ] && [ -w "$PREFIX/bin" ]; then
    BIN_DIR="$PREFIX/bin"
elif [ -w "/usr/local/bin" ]; then
    BIN_DIR="/usr/local/bin"
else
    BIN_DIR="$HOME/.local/bin"
    mkdir -p "$BIN_DIR"
fi

# Let pure native import loader also search ~/sodiumplus-compiler/
python3 - <<'___PY_IMP_HOME___'
p = "sdp_native_backend.sdp"
s = open(p, "r", encoding="utf-8", errors="replace").read()
old = '                tf = fopen(mp2, "rb");\n                if (tf) { fclose(tf); nat_append_file(mp2, "."); p += llen; continue; }'
new = (
    '                tf = fopen(mp2, "rb");\n'
    '                if (tf) { fclose(tf); nat_append_file(mp2, "."); p += llen; continue; }\n'
    '                const char* hm = getenv("HOME");\n'
    '                if (hm && hm[0]) {\n'
    '                    char mp3[512];\n'
    '                    snprintf(mp3, sizeof(mp3), "%s/sodiumplus-compiler/%s.sdp", hm, mod);\n'
    '                    tf = fopen(mp3, "rb");\n'
    '                    if (tf) { fclose(tf); char hd[512]; snprintf(hd, sizeof(hd), "%s/sodiumplus-compiler", hm); nat_append_file(mp3, hd); p += llen; continue; }\n'
    '                }'
)
if "mp3" not in s and old in s:
    open(p, "w", encoding="utf-8", newline="\n").write(s.replace(old, new, 1))
    print("[OK] Added ~/sodiumplus-compiler/ fallback to native import loader")
___PY_IMP_HOME___

# Build sodiumplus if missing or just updated
echo "==> Building sodiumplus..."
if [ ! -x "./sodiumplus" ]; then
    CC=$(command -v clang || command -v gcc)
    "$CC" -O3 -Wno-everything bootstrap.c -pthread -lm -ldl -o sodiumplus
fi
timeout 90 ./sodiumplus sodiumplus.sdp -o sodiumplus_new
mv -f sodiumplus_new sodiumplus
chmod +x sodiumplus

# Install binary + optional sdp_pure
echo "==> Installing binaries to $BIN_DIR..."
cp -f sodiumplus "$BIN_DIR/sodiumplus"
chmod 755 "$BIN_DIR/sodiumplus"
if [ -x "./sdp_pure" ]; then
    cp -f sdp_pure "$BIN_DIR/sdp_pure"
    chmod 755 "$BIN_DIR/sdp_pure"
fi

# Install stdlib / runtime .sdp modules to ~/sodiumplus-compiler/
LIB_DIR="$HOME/sodiumplus-compiler"
echo "==> Installing .sdp runtime & stdlib modules to $LIB_DIR..."
mkdir -p "$LIB_DIR"
rm -f "$LIB_DIR"/*.sdp
cp -f ./*.sdp "$LIB_DIR/"
for meta in bootstrap.c TUTORIAL.md README.md LICENSE LICENSE-EXCEPTION; do
    if [ -f "$meta" ]; then cp -f "$meta" "$LIB_DIR/"; fi
done

# Ensure BIN_DIR is in PATH for future shells (non-Termux ~/.local/bin case)
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *)
        for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.profile"; do
            if [ -f "$rc" ] && ! grep -q "$BIN_DIR" "$rc"; then
                printf '\nexport PATH="%s:$PATH"\n' "$BIN_DIR" >> "$rc"
                echo "[OK] Added $BIN_DIR to $rc (restart shell or run: export PATH=\"$BIN_DIR:\$PATH\")"
            fi
        done
        ;;
esac

echo ""
echo "==> Verifying global 'sodiumplus' from outside the repo..."
TEST_DIR="${PREFIX:+$PREFIX/tmp}/sdp_global_test"
if [ -z "${PREFIX:-}" ]; then TEST_DIR="/tmp/sdp_global_test"; fi
rm -rf "$TEST_DIR" && mkdir -p "$TEST_DIR"
(
    cd "$TEST_DIR"
    "$BIN_DIR/sodiumplus" version
    printf 'say "Global native OK";\n' > t1.sdp
    "$BIN_DIR/sodiumplus" t1.sdp -o t1 && ./t1
    printf 'import sdp_std;\nfn main() -> int {\n    println("Global stdlib OK");\n    return 0;\n}\n' > t2.sdp
    "$BIN_DIR/sodiumplus" t2.sdp -o t2 && ./t2
)
rm -rf "$TEST_DIR"

echo ""
echo "[DONE] Installed! You can now run 'sodiumplus' from ANY directory."
echo "       (To remove later: ./install.sh --uninstall)"
