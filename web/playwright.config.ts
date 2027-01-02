import { defineConfig } from "@playwright/test";

const port = 14321;

export default defineConfig({
  testMatch: "review.spec.ts",
  workers: 1,
  use: {
    baseURL: `http://127.0.0.1:${port}`,
    reducedMotion: "reduce",
  },
  webServer: {
    command: `wrangler dev --local --ip 127.0.0.1 --port ${port}`,
    wait: { stdout: new RegExp(`Ready on .*:${port}`) },
    timeout: 60_000,
  },
});
