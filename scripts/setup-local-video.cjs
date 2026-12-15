"use strict";

const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");

const target = path.resolve(__dirname, "../.firebase/local-video");
const archive = path.join(target, "ffmpeg-9.1-essentials.zip");
const source = "https://www.gyan.dev/ffmpeg/builds/packages/ffmpeg-9.1-essentials_build.zip";
const expected = "b9bbbb3acece000cbeec994f856649354e52c773807841e78908374b24d658fd";
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");
const command = (binary, args, options) => execFileSync(binary, args, {
  windowsHide: true, timeout: 60000, ...options,
});

async function setup() {
  assert(process.platform === "win32" && process.arch === "x64", "Local video setup requires Windows x64.");
  const compiler = path.join(process.env.WINDIR, "Microsoft.NET/Framework64/v4.0.30319/csc.exe");
  const tar = path.join(process.env.WINDIR, "System32/tar.exe");
  assert(fs.existsSync(compiler) && fs.existsSync(tar), "The .NET Framework compiler and Windows tar are required.");
  fs.mkdirSync(target, { recursive: true });
  if (!fs.existsSync(archive)) {
    const response = await fetch(source, { redirect: "error", signal: AbortSignal.timeout(180000) });
    assert(response.ok && response.body, "Portable FFmpeg download failed.");
    const chunks = [];
    let size = 0;
    for await (const chunk of response.body) {
      size += chunk.length;
      assert(size <= 130_000_000, "Portable FFmpeg archive exceeded its download bound.");
      chunks.push(chunk);
    }
    const bytes = Buffer.concat(chunks);
    assert.equal(sha(bytes), expected, "Portable FFmpeg download did not match the pinned SHA-256.");
    fs.writeFileSync(archive, bytes, { flag: "wx" });
  }
  assert.equal(sha(fs.readFileSync(archive)), expected, "Local FFmpeg archive did not match the pinned SHA-256.");
  const entries = command(tar, ["-tf", archive], { encoding: "utf8" }).split(/\r?\n/);
  for (const name of ["ffmpeg.exe", "ffprobe.exe", "LICENSE"]) {
    const matches = entries.filter((entry) => path.posix.basename(entry) === name);
    assert.equal(matches.length, 1, "Unexpected entries for " + name);
    const content = command(tar, ["-xOf", archive, matches[0]], { maxBuffer: 125_000_000 });
    const destination = path.join(target, name);
    if (!fs.existsSync(destination)) fs.writeFileSync(destination, content, { flag: "wx" });
    assert.equal(sha(fs.readFileSync(destination)), sha(content), "Existing " + name + " differs from the verified archive.");
  }
  const job = path.join(target, "local-video-job.exe");
  command(compiler, ["/nologo", "/platform:x64", "/optimize+", "/out:" + job,
    path.join(__dirname, "local-video-job.cs")], { stdio: "inherit" });
  for (const tool of ["ffprobe", "ffmpeg"]) {
    console.log(command(job, [tool, "-version"], { encoding: "utf8", timeout: 26000 }).split(/\r?\n/)[0]);
  }
}

setup().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
