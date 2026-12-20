import convex from "@convex-dev/eslint-plugin";
import tsParser from "@typescript-eslint/parser";
import globals from "globals";

const correctness = {
  "no-dupe-keys": "error",
  "no-func-assign": "error",
  "no-unreachable": "error",
  "valid-typeof": "error",
};
const style = {
  "no-trailing-spaces": "warn",
};

export default [
  {
    ignores: ["backend/convex/_generated/**"],
  },
  {
    files: ["**/*.{js,mjs,cjs}"],
    languageOptions: { globals: globals.node },
    rules: {
      ...correctness,
      ...style,
      "no-undef": "error",
      "no-unused-vars": ["warn", { args: "none", caughtErrors: "none" }],
    },
  },
  {
    files: ["site/**/*.js"],
    languageOptions: { sourceType: "module", globals: globals.browser },
  },
  {
    files: [
      "site/{canonical,convex-config,diagnostics-config,diagnostics-release,diagnostics,landing,operations-config,status,support,vercel-analytics,waitlist-config}.js",
    ],
    languageOptions: { sourceType: "script" },
  },
  {
    files: ["scripts/verify-marketing-preview.js"],
    languageOptions: { globals: globals.browser },
  },
  {
    files: ["backend/**/*.ts"],
    languageOptions: { parser: tsParser },
    rules: { ...correctness, ...style },
  },
  {
    files: ["backend/convex/**/*.ts"],
    plugins: { "@convex-dev": convex },
    rules: {
      "@convex-dev/no-old-registered-function-syntax": "error",
      "@convex-dev/require-args-validator": "error",
      "@convex-dev/no-schema-import-cycle": "error",
      "@convex-dev/no-filter-in-query": "warn",
      "@convex-dev/no-collect-in-query": "warn",
      "@convex-dev/no-top-of-hour-crons": "warn",
    },
  },
];
