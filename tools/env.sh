export MACOSX_DEPLOYMENT_TARGET=13.0
export CARGO_TARGET_DIR="$PWD/build/target"
export CLANG_MODULE_CACHE_PATH="$PWD/build/ModuleCache"
if [ -x "$PWD/.tools/cargo/bin/cargo" ]; then
    export RUSTUP_HOME="$PWD/.tools/rustup"
    export CARGO_HOME="$PWD/.tools/cargo"
    export PATH="$CARGO_HOME/bin:$PATH"
fi
