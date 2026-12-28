import fs from "fs";
import os from "os";
import path from "path";
import { defineConfig } from "@playwright/test";

const port = Number(process.env.PLAYWRIGHT_PORT || 3107);
const baseURL = `http://127.0.0.1:${port}`;
const chromeCandidates = [
  process.env.CHROME_EXECUTABLE,
  "/usr/bin/google-chrome",
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/Applications/Chromium.app/Contents/MacOS/Chromium",
].filter((p): p is string => Boolean(p));
const executablePath = chromeCandidates.find((p) => fs.existsSync(p));

let e2eDataDir = process.env.PLAYWRIGHT_E2E_DATA_DIR || "";
if (!e2eDataDir) {
  e2eDataDir = fs.mkdtempSync(path.join(os.tmpdir(), "peelpage-admin-e2e-"));
  process.env.PLAYWRIGHT_E2E_DATA_DIR = e2eDataDir;
  process.env.PLAYWRIGHT_OWNED_DATA_DIR = "1";
}

export default defineConfig({
  testDir: "./e2e",
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 60_000,
  expect: {
    timeout: 10_000,
  },
  reporter: [["list"]],
  globalTeardown: "./e2e/global-teardown.ts",
  use: {
    baseURL,
    headless: true,
    launchOptions: {
      executablePath,
      args: ["--no-sandbox", "--disable-dev-shm-usage"],
    },
    trace: "off",
    screenshot: "off",
    video: "off",
  },
  webServer: {
    command: `npx next start -H 127.0.0.1 -p ${port}`,
    url: `${baseURL}/login`,
    reuseExistingServer: false,
    timeout: 60_000,
    env: {
      ...process.env,
      NODE_ENV: "production",
      PORT: String(port),
      ADMIN_EMAIL: process.env.E2E_ADMIN_EMAIL || "admin@peelpage.app",
      ADMIN_PASSWORD: process.env.E2E_ADMIN_PASSWORD || "e2e-admin-password-2026",
      ADMIN_SESSION_SECRET:
        process.env.E2E_ADMIN_SESSION_SECRET || "e2e-dedicated-session-secret-9f8e7d6c5b4a",
      ADMIN_DATA_DIR: e2eDataDir,
      ADMIN_ALLOW_LOCAL_STORE: "1",
      ADMIN_COOKIE_SECURE: "false",
      ADMIN_TRUST_PROXY: "false",
      SUPABASE_URL: "",
      SUPABASE_SERVICE_ROLE_KEY: "",
    },
  },
});
