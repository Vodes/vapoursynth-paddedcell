set windows-shell := ["powershell.exe", "-NoLogo", "-NoProfile", "-Command"]

sync:
    uv sync --no-install-project

[working-directory: 'zig']
build-zig: sync
    uv run --no-sync python -m ziglang build -Doptimize=fast

[working-directory: 'zig']
test-zig: sync
    uv run --no-sync python -m ziglang build test

[windows]
[working-directory: 'odin']
build-odin:
    New-Item -ItemType Directory -Force out | Out-Null
    odin build src -build-mode:shared -o:speed -out:out/paddedcell.dll

[unix]
[working-directory: 'odin']
build-odin:
    mkdir -p out
    odin build src -build-mode:shared -o:speed -out:out/libpaddedcell$(if [ "$(uname)" = "Darwin" ]; then echo .dylib; else echo .so; fi)

[working-directory: 'odin']
test-odin-vs:
    odin test vs

[working-directory: 'odin']
test-odin-src:
    odin test src

test-odin: test-odin-vs test-odin-src

test: sync build-zig build-odin test-zig test-odin
    uv run --no-sync pytest tests/test_paddedcell.py -v

bench: sync build-zig build-odin
    uv run --no-sync python tests/bench_paddedcell.py
