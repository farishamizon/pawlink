"use strict";

const { execFile } = require("node:child_process");
const fs = require("node:fs/promises");
const http = require("node:http");
const os = require("node:os");
const path = require("node:path");
const { promisify } = require("node:util");
const { maxPhoto } = require("../found-pet-image");
const { maxVideo, sanitizeVideoWithExecutor } = require("../found-pet-video");

const run = promisify(execFile);
const prlimit = "/usr/bin/prlimit";
const launcher = "/usr/local/bin/decoder-launcher";
const { stage, production, serviceName } = require("./config");
const childEnv = {
  PATH: "/usr/bin:/usr/local/bin",
  LANG: "C.UTF-8",
  UV_THREADPOOL_SIZE: "1",
  NODE_OPTIONS: "--max-old-space-size=128",
};
const executable = { ffmpeg: "/usr/bin/ffmpeg", ffprobe: "/usr/bin/ffprobe" };

function bounded(target, args, { timeout, maxBytes, cpu, addressSpace, signal }) {
  return run(prlimit, [
    "--cpu=" + cpu, "--fsize=" + maxBytes,
    ...(addressSpace ? ["--as=" + addressSpace] : []),
    "--", launcher, target, ...args,
  ], {
    timeout, maxBuffer: 2_000_000, killSignal: "SIGKILL", env: childEnv, signal,
  });
}

async function verifySandbox() {
  const result = await bounded(process.execPath, ["-e", [
    "const socket = require('node:net').connect(1, '127.0.0.1');",
    "socket.once('connect', () => process.exit(3));",
    "socket.once('error', (error) => process.exit(error.code === 'EPERM' ? 0 : 4));",
  ].join("")], { timeout: 3000, maxBytes: maxPhoto, cpu: 3 });
  if (result.stderr) throw new Error("Decoder sandbox could not be verified.");
}

async function photo(bytes, signal) {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "pawlink-image-"));
  try {
    const source = path.join(directory, "source");
    const target = path.join(directory, "approved.jpg");
    await fs.writeFile(source, bytes, { flag: "wx" });
    const output = await bounded(process.execPath, [
      path.join(__dirname, "photo-child.js"), source, target,
    ], { timeout: 9500, maxBytes: maxPhoto, cpu: 8, signal });
    const info = JSON.parse(output.stdout);
    return { data: await fs.readFile(target), info };
  } finally {
    for (const name of ["source", "approved.jpg"]) {
      await fs.unlink(path.join(directory, name)).catch(error => {
        if (error.code !== "ENOENT") throw error;
      });
    }
    await fs.rmdir(directory);
  }
}

function video(bytes, signal) {
  return sanitizeVideoWithExecutor(bytes, async (tool, args) => {
    const result = await bounded(executable[tool], args, {
      timeout: 26000, maxBytes: maxVideo, cpu: 22, addressSpace: 805_306_368, signal,
    });
    return result.stdout;
  });
}

async function readExact(request, expected) {
  let offset = 0;
  const bytes = Buffer.allocUnsafe(expected);
  for await (const chunk of request) {
    if (offset + chunk.length > expected) throw new RangeError("Unexpected request size.");
    chunk.copy(bytes, offset);
    offset += chunk.length;
  }
  if (offset !== expected) throw new RangeError("Unexpected request size.");
  return bytes;
}

function rejectInvalidRequest(request, response) {
  // Finish consuming the transport without buffering the rejected body. Closing
  // an HTTP/1 upload mid-stream can turn the intended 400 into a proxy 503.
  const timer = setTimeout(() => request.destroy(), 12000);
  request.once("close", () => clearTimeout(timer));
  request.once("end", () => response.writeHead(400).end());
  request.resume();
}

async function main() {
  const expectedProject = process.env.PAWLINK_DECODER_PROJECT;
  if (process.platform !== "linux" || process.arch !== "x64" ||
      process.env.K_SERVICE !== serviceName ||
      ![stage, production].includes(expectedProject)) {
    throw new Error("Invalid media decoder environment.");
  }
  const project = await fetch("http://metadata.google.internal/computeMetadata/v1/project/project-id", {
    headers: { "Metadata-Flavor": "Google" },
    redirect: "error",
    signal: AbortSignal.timeout(2500),
  });
  if (!project.ok || project.headers.get("metadata-flavor") !== "Google" ||
      (await project.text()).trim() !== expectedProject) {
    throw new Error("The media decoder could not verify its project.");
  }
  await verifySandbox();
  let active = false;
  const server = http.createServer({ headersTimeout: 5000, requestTimeout: 12000 }, async (req, res) => {
    const handle = req.url === "/photo" ? photo : req.url === "/video" ? video : null;
    if (req.method !== "POST" || !handle) { res.writeHead(404).end(); return; }
    if (active) { res.writeHead(429).end(); return; }
    const limit = handle === photo ? maxPhoto : maxVideo;
    const size = Number(req.headers["content-length"]);
    if (req.headers["content-type"] !== "application/octet-stream" ||
        !/^\d+$/.test(req.headers["content-length"] ?? "") || !Number.isSafeInteger(size) ||
        size < 1 || size > limit || req.headers["transfer-encoding"]) {
      rejectInvalidRequest(req, res);
      return;
    }
    active = true;
    const controller = new AbortController();
    res.once("close", () => controller.abort());
    const timeout = setTimeout(() => controller.abort(), handle === photo ? 11500 : 85000);
    try {
      const bytes = await readExact(req, size);
      const { data, info } = await handle(bytes, controller.signal);
      if (!data.length || data.length > limit || !Number.isSafeInteger(info.width) ||
          !Number.isSafeInteger(info.height) || info.width < 1 || info.height < 1 ||
          (handle === video && (!Number.isSafeInteger(info.durationMs) || info.durationMs < 1 ||
            info.durationMs > 30000))) throw new Error("Invalid decoder output.");
      res.writeHead(200, {
        "content-type": handle === photo ? "image/jpeg" : "video/mp4",
        "content-length": data.length,
        "cache-control": "private, no-store",
        "x-media-width": info.width,
        "x-media-height": info.height,
        ...(handle === video && { "x-media-duration-ms": info.durationMs }),
      }).end(data);
    } catch (error) {
      if (!res.destroyed) res.writeHead(error.code === 125 ? 503 : 422).end();
    } finally {
      clearTimeout(timeout);
      active = false;
    }
  });
  server.listen(Number(process.env.PORT) || 8080, "0.0.0.0");
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
