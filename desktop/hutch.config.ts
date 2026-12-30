// @hutch cli=0.31.0 cottontail=0.7.3
// Desktop shell (Electrobun) around the web build in ../dist.
// `bun run desktop:*` in the repository root copies ../dist to ./web first.
export default {
	scripts: {
		install: ["hutch", "install", "--frozen-lockfile"],
		start: ["hutch", "electrobun", "dev"],
		build: ["hutch", "electrobun", "build", "--env=canary"],
	},
	electrobun: {
		version: "2.0.8",
	},
};
