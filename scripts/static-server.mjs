import { createServer } from "node:http";
import { createReadStream, existsSync, statSync } from "node:fs";
import { extname, join, normalize, resolve } from "node:path";

const host = process.env.HOST || "127.0.0.1";
const port = Number(process.env.PORT || 8000);
const rootDir = resolve(process.cwd());

const mimeTypes = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".nii": "application/octet-stream",
  ".gz": "application/gzip",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".svg": "image/svg+xml",
  ".txt": "text/plain; charset=utf-8"
};

function safeJoin(base, target) {
  const targetPath = normalize(target).replace(/^([\\/])+/, "");
  const finalPath = resolve(join(base, targetPath));
  if (!finalPath.startsWith(base)) {
    return null;
  }
  return finalPath;
}

function send404(res) {
  res.statusCode = 404;
  res.setHeader("Content-Type", "text/plain; charset=utf-8");
  res.end("Not found");
}

const server = createServer((req, res) => {
  const requestUrl = new URL(req.url || "/", `http://${req.headers.host || "localhost"}`);
  let pathname = decodeURIComponent(requestUrl.pathname);

  if (pathname === "/") {
    pathname = "/index.html";
  }

  let filePath = safeJoin(rootDir, pathname);
  if (!filePath || !existsSync(filePath)) {
    return send404(res);
  }

  const info = statSync(filePath);
  if (info.isDirectory()) {
    const indexFile = join(filePath, "index.html");
    if (!existsSync(indexFile)) {
      return send404(res);
    }
    filePath = indexFile;
  }

  const ext = extname(filePath).toLowerCase();
  const contentType = mimeTypes[ext] || "application/octet-stream";
  res.statusCode = 200;
  res.setHeader("Content-Type", contentType);
  res.setHeader("Cache-Control", "no-store");

  const stream = createReadStream(filePath);
  stream.on("error", () => {
    res.statusCode = 500;
    res.end("Internal server error");
  });
  stream.pipe(res);
});

server.listen(port, host, () => {
  console.log(`Static server running at http://${host}:${port}`);
  console.log(`Serving: ${rootDir}`);
});
