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
import { dirname, extname, join } from "node:path";
import { fileURLToPath } from "node:url";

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

/** The extension an image type gets; unknown types are stored as .bin and served as such */
export function coverExt(contentType) {
  const t = String(contentType ?? "").split(";")[0].trim().toLowerCase();
  if (t === "image/jpeg" || t === "image/jpg") return ".jpg";
  if (t === "image/png") return ".png";
  if (t === "image/webp") return ".webp";
  if (t === "image/gif") return ".gif";
  if (t === "image/svg+xml") return ".svg";
  return ".bin";
}

/** Writes the bytes into the covers directory and returns the path the board serves them at */
export function saveCover(bytes, contentType) {
  const dir = coversDir();
  if (!existsSync(dir)) mkdirSync(dir, { recursive: true });
  const name = coverName(bytes, coverExt(contentType));
  writeFileSync(join(dir, name), bytes);
  return `/covers/${name}`;
}
