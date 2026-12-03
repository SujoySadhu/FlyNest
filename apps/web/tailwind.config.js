export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        brand: { DEFAULT: "#12536B", deep: "#0B3343", soft: "#E8F2F6" },
        accent: { DEFAULT: "#086B59", hover: "#065444", soft: "#E2F3EC" },
        ink: "#142F39",
        secondary: "#4B626B",
        canvas: "#F5F8F8",
        surface: "#FFFFFF",
        line: "#D4DFE1",
        control: "#809298",
        success: { DEFAULT: "#176047", soft: "#E3F3EA" },
        warning: { DEFAULT: "#79500A", soft: "#FFF1D2" },
        danger: { DEFAULT: "#993C39", soft: "#FBECEA" },
        quiet: { DEFAULT: "#455762", soft: "#E8EDF0" },
      },
      maxWidth: { content: "69rem" },
      boxShadow: {
        card: "0 3px 16px rgb(13 48 58 / 0.05)",
        float: "0 14px 40px rgb(13 48 58 / 0.11)",
      },
      fontFamily: {
        sans: [
          "system-ui",
          "-apple-system",
          "BlinkMacSystemFont",
          "Segoe UI",
          "sans-serif",
        ],
      },
    },
  },
  plugins: [],
};
