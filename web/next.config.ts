import type { NextConfig } from "next";

const config: NextConfig = {
  devIndicators: false,
  poweredByHeader: false,
  turbopack: { rules: { "*.md": { type: "text" } } },
};
export default config;
