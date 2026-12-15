"use strict";

const { execFile } = require("node:child_process");
const fs = require("node:fs");
const files = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const { promisify } = require("node:util");
const { HttpsError } = require("firebase-functions/v2/https");

const maxVideo = 20_000_000;
const maxDuration = 30;
const job = path.resolve(__dirname, "../.firebase/local-video/local-video-job.exe");
const run = promisify(execFile);
let active = false;
let health;

function videoAvailable() {
  return process.platform === "win32" && process.env.FUNCTIONS_EMULATOR === "true" &&
    process.env.GCLOUD_PROJECT === "demo-pawlink" &&
    [job, "ffprobe.exe", "ffmpeg.exe"].every((entry) =>
      fs.existsSync(path.resolve(path.dirname(job), entry)));
}

function invalid(message) {
  return new HttpsError("invalid-argument", message);
}

async function execute(tool, args) {
  try {
    return (await run(job, [tool, ...args], {
      windowsHide: true, timeout: 26000, maxBuffer: 2_000_000,
    })).stdout;
  } catch (error) {
    if (error.code === 125 || error.code === "ENOENT") {
      throw new HttpsError("unavailable", "The bounded local video worker is unavailable.");
    }
    throw invalid("The video is damaged, unsupported, or exceeded the processing limits.");
  }
}

const inputArgs = (format) => [
  "-protocol_whitelist", "file", "-format_whitelist", "mov,matroska,webm",
  "-max_alloc", "67108864", "-f", format, ...(format === "mov" ? ["-enable_drefs", "0"] : []),
];

async function verifyVideoWorker() {
  if (!videoAvailable()) return false;
  health ??= Promise.all([execute("ffprobe", ["-version"]), execute("ffmpeg", ["-version"])])
    .then(() => true, () => { health = undefined; return false; });
  return health;
}

function inputFormat(bytes) {
  if (bytes.toString("ascii", 4, 8) === "ftyp") return "mov";
  if (bytes.subarray(0, 4).equals(Buffer.from([0x1a, 0x45, 0xdf, 0xa3]))) return "matroska";
  throw invalid("Choose an MP4, MOV or WebM video.");
}

async function inspect(file, format, execute) {
  const result = JSON.parse(await execute("ffprobe", [
    "-v", "error", ...inputArgs(format), "-show_format", "-show_streams", "-show_packets",
    "-show_entries", "format=duration:stream=index,codec_name,codec_type,width,height,avg_frame_rate,sample_rate:packet=stream_index,pts_time,duration_time:packet_side_data=side_data_type,discard_padding",
    "-of", "json", file,
  ]));
  const streams = result.streams ?? [];
  const video = streams.find((stream) => stream.codec_type === "video");
  const audio = streams.find((stream) => stream.codec_type === "audio");
  const [fps, divisor] = String(video?.avg_frame_rate).split("/").map(Number);
  if (!video || streams.length > (audio ? 2 : 1) ||
      !["h264", "hevc", "vp8", "vp9", "av1"].includes(video.codec_name) ||
      (audio && !["aac", "opus", "vorbis", "mp3"].includes(audio.codec_name)) ||
      video.width < 1 || video.height < 1 || video.width > 1920 || video.height > 1920 ||
      video.width * video.height > 2_073_600 || !(fps / divisor > 0 && fps / divisor <= 60)) {
    throw invalid("Use a supported video up to 1080p and 60 frames per second.");
  }
  const packets = result.packets ?? [];
  if (!packets.length || packets.length > 8000) throw invalid("The video timing could not be verified.");
  let end = 0;
  let videoPackets = 0;
  const lastAudioPacket = audio && packets.findLast((packet) => packet.stream_index === audio.index);
  for (const packet of packets) {
    const at = Number(packet.pts_time);
    const duration = Number(packet.duration_time);
    // A small negative AAC/H.264 preroll is outside the presentation timeline.
    if (!Number.isFinite(at) || at < -0.25 || !Number.isFinite(duration) || duration <= 0) {
      throw invalid("The video timing could not be verified.");
    }
    if (packet.stream_index === video.index) videoPackets++;
    // MP4 can mark the last AAC frame's encoder padding as non-presented samples.
    const discard = packet === lastAudioPacket && audio.codec_name === "aac"
      ? packet.side_data_list?.find((entry) => entry.side_data_type === "Skip Samples")?.discard_padding ?? 0
      : 0;
    const audioPadding = discard ? discard / Number(audio.sample_rate) : 0;
    if (!Number.isSafeInteger(discard) || discard < 0 || !Number.isFinite(audioPadding) ||
        audioPadding > duration + 0.000001 || audioPadding > 0.05) {
      throw invalid("The video timing could not be verified.");
    }
    end = Math.max(end, at + duration - audioPadding);
  }
  const declared = result.format?.duration == null ? 0 : Number(result.format.duration);
  const duration = Math.max(declared, end);
  if (!videoPackets || !Number.isFinite(duration) || duration <= 0 || duration > maxDuration + 0.000001) {
    throw invalid("Video must be 30 seconds or shorter.");
  }
  return { width: video.width, height: video.height, durationMs: Math.ceil(Math.min(duration, maxDuration) * 1000) };
}

async function sanitizeVideo(bytes) {
  if (!videoAvailable()) throw new HttpsError("unavailable", "Local video processing is unavailable.");
  return sanitizeVideoWithExecutor(bytes, execute);
}

async function sanitizeVideoWithExecutor(bytes, execute) {
  if (bytes.length < 12 || bytes.length > maxVideo) throw invalid("Video must be 20 MB or smaller.");
  const format = inputFormat(bytes);
  if (active) throw new HttpsError("unavailable", "Video processing is busy. Retry in a moment.");
  active = true;
  let directory;
  try {
    directory = await files.mkdtemp(path.join(os.tmpdir(), "pawlink-video-"));
    const source = path.join(directory, "source");
    const output = path.join(directory, "approved.mp4");
    await files.writeFile(source, bytes, { flag: "wx" });
    await inspect(source, format, execute);
    await execute("ffmpeg", [
      "-nostdin", "-v", "error", "-xerror", ...inputArgs(format), "-threads", "1", "-i", source,
      "-map", "0:v:0", "-map", "0:a:0?", "-map_metadata", "-1", "-map_metadata:s", "-1", "-map_chapters", "-1",
      "-filter_threads", "1", "-vf", "scale='min(1280,iw)':'min(1280,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1",
      "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast", "-threads", "1",
      "-b:v", "2M", "-maxrate", "3M", "-bufsize", "3M", "-c:a", "aac", "-b:a", "96k",
      "-af", "atrim=duration=29.95",
      "-t", "30", "-fs", String(maxVideo), "-movflags", "+faststart", "-n", output,
    ]);
    const stat = await files.stat(output);
    if (!stat.size || stat.size >= maxVideo) throw invalid("The processed video exceeds 20 MB.");
    const info = await inspect(output, "mov", execute);
    return { data: await files.readFile(output), info };
  } finally {
    active = false;
    if (directory && path.dirname(directory) === path.resolve(os.tmpdir()) &&
        path.basename(directory).startsWith("pawlink-video-")) {
      await files.rm(directory, { recursive: true, force: true });
    }
  }
}

module.exports = { maxVideo, sanitizeVideo, sanitizeVideoWithExecutor, verifyVideoWorker, videoAvailable };
