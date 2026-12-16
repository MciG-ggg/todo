// Covers for the reading list: the images that go with a link.
//
// A cover is downloaded from the article's host and kept next to the board's data (data/covers), not in the web folder:
// the web folder is the source code, and these are fetched files. The board serves them at /covers/<name>.
//
// Why download at all: the article's host often refuses hot-linking (WeChat checks the Referer), so a page that points
// straight at the remote image ends up with a broken picture.

import { createHash } from "node:crypto";
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

/**
 * The directory the covers live in: the board's data directory (TODO_DIR).
 *
 * The server and the CLI must agree on this, or the CLI writes a cover the server cannot find. The server runs under
 * launchd with TODO_DIR set to the real data directory, while a CLI run in a terminal usually has no TODO_DIR at all —
 * so the CLI reads the same variable, and the default here points at the same place the board uses when it is installed.
 */
export const coversDir = () => join(process.env.TODO_DIR || join(homedir(), ".local/share/todo"), "covers");

/** The name a cover gets: a hash of the image bytes, so the same image is stored once */
export const coverName = (bytes, ext) => `${createHash("sha256").update(bytes).digest("hex").slice(0, 20)}${ext}`;

/** The extension the image bytes actually are; unknown bytes are refused instead of being stored as an unserved file */
export function coverExt(bytes) {
  const b = Buffer.isBuffer(bytes) ? bytes : Buffer.from(bytes ?? []);
  if (b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return ".jpg";
  if (b.length >= 8 && b.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return ".png";
  if (b.length >= 6) {
    const sig = b.subarray(0, 6).toString("ascii");
    if (sig === "GIF87a" || sig === "GIF89a") return ".gif";
  }
  if (b.length >= 12 && b.subarray(0, 4).toString("ascii") === "RIFF" && b.subarray(8, 12).toString("ascii") === "WEBP") return ".webp";
  return "";
}

/** Writes the bytes into the covers directory and returns the path the board serves them at */
export function saveCover(bytes) {
  const ext = coverExt(bytes);
  if (!ext) return "";
  const dir = coversDir();
  if (!existsSync(dir)) mkdirSync(dir, { recursive: true });
  const name = coverName(bytes, ext);
  writeFileSync(join(dir, name), bytes);
  return `/covers/${name}`;
}
