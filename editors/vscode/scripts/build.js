// editors/vscode/scripts/build.js
const esbuild = require("esbuild");
const fs = require("fs");

fs.rmSync("dist", { recursive: true, force: true });
esbuild.buildSync({
  entryPoints: ["extension.js"],
  bundle: true,
  platform: "node",
  format: "cjs",
  target: "node20",
  external: ["vscode"],
  outfile: "dist/extension.js",
  sourcemap: false,
  minify: true,
  legalComments: "eof",
});
