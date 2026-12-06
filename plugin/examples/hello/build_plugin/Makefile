all:
	(cd ..; cargo build --release --target wasm32-wasip2)
	cp ../target/wasm32-wasip2/release/hello.wasm hello.wasm
	mkdir -p ../../../../assets/plugins
	tar cvf ../../../../assets/plugins/hello.plugin.tar hello.wasm plugin.toml
