import type { ElectrobunConfig } from "electrobun";

// The UI and the WebAssembly engine are the static web build (../dist),
// copied to ./web before building. The main process only opens a window.
export default {
	app: {
		name: "solved-rubik",
		identifier: "app.solved-rubik.desktop",
		version: "0.1.0-alpha.2",
	},
	build: {
		mainProcess: "bun",
		bun: {
			entrypoint: "src/bun/index.ts",
		},
		copy: {
			web: "views/mainview",
		},
		mac: { bundleCEF: false },
		linux: { bundleCEF: false },
		win: { bundleCEF: false },
	},
} satisfies ElectrobunConfig;
