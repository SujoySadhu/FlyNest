import js from "@eslint/js";

export default [
  js.configs.recommended,
  {
    files: ["**/*.js"],
    languageOptions: {
      globals: Object.fromEntries(
        [
          "Buffer",
          "URL",
          "process",
          "setTimeout",
          "clearTimeout",
          "structuredClone",
        ].map((name) => [name, "readonly"]),
      ),
    },
  },
];
