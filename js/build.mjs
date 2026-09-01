import { build } from "esbuild";

await build({
  entryPoints: ["js/src/index.js"],
  outfile: "assets/funicular-opentelemetry.js",
  bundle: true,
  minify: true,
  format: "iife",
  platform: "browser",
  target: ["es2020"],
  legalComments: "eof",
  banner: {
    js: "/* GENERATED from js/src/index.js for funicular-opentelemetry 0.1.0.pre.1 — run `npm run build`; do not edit. */",
  },
});
