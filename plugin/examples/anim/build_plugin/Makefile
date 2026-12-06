all:
	(cd ..; cargo build --release --target wasm32-wasip2)
	cp ../target/wasm32-wasip2/release/anim.wasm anim.wasm
	mkdir -p ../../../../assets/plugins
	tar cvf ../../../../assets/plugins/lizard.plugin.tar anim.wasm plugin.toml common voxygen
