import fs from "fs";

export default async function globalTeardown() {
  if (process.env.PLAYWRIGHT_OWNED_DATA_DIR === "1" && process.env.PLAYWRIGHT_E2E_DATA_DIR) {
    fs.rmSync(process.env.PLAYWRIGHT_E2E_DATA_DIR, { recursive: true, force: true });
  }
}
