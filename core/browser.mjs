// A site that answers with a bot challenge wants a browser. This drives a local headless Chrome once: it renders
// the page, hands back the DOM and a picture of it.
//
// Chrome is used because it is already on this machine and it takes the same network path as the user's browser, so
// a page that opens for them opens here too. Nothing leaves the machine: the page is rendered locally, not sent to
// a third party.
//
// The DOM is what the page says about itself (og:title, og:image); the picture is the page as it looks, and it
// serves as the cover when the site's own image cannot be downloaded.
import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

export const CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

/** Renders a page in a headless Chrome and returns its DOM and a picture of it; null when that does not work. */
export function renderInBrowser(url, options = {}) {
  const {
    chrome = CHROME,
    timeoutMs = 30_000,
    windowSize = "1200,900",
  } = options;
  if (!chrome || !existsSync(chrome)) return Promise.resolve(null);

  const dir = mkdtempSync(join(tmpdir(), "todo-browser-"));
  const shot = join(dir, "shot.png");
  const child = spawn(
    chrome,
    [
      "--headless=new",
      "--disable-gpu",
      "--no-first-run",
      "--no-default-browser-check",
      `--user-data-dir=${dir}`,
      `--timeout=${timeoutMs}`,
      `--window-size=${windowSize}`,
      "--dump-dom",
      `--screenshot=${shot}`,
      url,
    ],
    { stdio: ["ignore", "pipe", "ignore"] }
  );

  return new Promise((resolve) => {
    let dom = "";
    let settled = false;
    const finish = (value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      try { child.kill("SIGKILL"); } catch {}
      try { rmSync(dir, { recursive: true, force: true }); } catch {}
      resolve(value);
    };
    // Chrome stops itself after --timeout; this is the backstop for when it does not.
    const timer = setTimeout(() => finish(null), timeoutMs + 15_000);
    child.stdout.on("data", (chunk) => { dom += chunk; });
    child.on("error", () => finish(null));
    child.on("close", (code) => {
      let screenshot = null;
      try {
        if (existsSync(shot)) screenshot = readFileSync(shot);
      } catch {}
      finish(code === 0 && dom ? { dom, screenshot } : null);
    });
  });
}
