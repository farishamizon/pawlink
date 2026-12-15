# Found Pet Report video on demo-pawlink

The local browser can submit text only, photos, a video, or photos and a video
together. A report supports up to three photos of 5,000,000 bytes each and one
video of 20,000,000 bytes and 30 seconds, with a combined limit of 35,000,000
bytes. Production builds omit both the local media UI and its Functions
endpoints.

## User-confirmed browser acceptance

The user confirmed that combined photo-and-video submission, local preview
and removal, owner report viewing and playback, and playback controls all
worked. Videos over the file-size or duration limit were rejected.

## Setup and demonstration

### Native Android verification

The API 35 Pixel 8 emulator opened an owner-only report photo and played its
video. Play, pause, seeking, and resume were exercised. After the emulator
disconnected, the next app launch removed the interrupted playback file. The
demo debug APK and Flutter Web compiled successfully.

Pending on a physical Android device: audible AAC playback, rotation and
landscape controls, pause on backgrounding, and immediate cache removal on
close and logout. These checks were not marked as passed.

From the repository on 64-bit Windows:

```powershell
node --use-system-ca scripts/setup-local-video.cjs
node scripts/seed-local-firebase.cjs
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 7357 --dart-define=USE_FIREBASE_EMULATORS=true
```

Use the existing isolated emulator launcher when the suite is stopped. The
setup script validates the pinned portable Windows FFmpeg and FFprobe 9.1
Essentials ZIP and its extracted files, compiles the Windows Job Object
runner with the installed .NET Framework compiler, and verifies both tools
through the runner. It writes tools to the ignored `.firebase/local-video/`
directory. The Gyan essentials build is GPLv3 and includes libx264. This
setup is for local development and does not distribute the binaries with the
app. Review redistribution obligations and codec licensing before selecting
a staging or production runtime. [Windows build source](https://www.gyan.dev/ffmpeg/builds/) · [FFmpeg licensing](https://ffmpeg.org/legal.html)

1. As a signed-out browser user, open
   `http://127.0.0.1:7357/pet/postscreeningpubliclost` and choose **I Found This Pet**.
2. Fill in a sighting location. Under **Video (optional)**, choose a gallery
   clip or use **Record video** on a device whose browser offers capture.
   Use the preview controls, try removal, and attach the clip again. Add photos
   if desired. The server will reject unsupported or over-limit media even if
   the browser shows a preview.
3. Submit the report and wait for the upload and validation status to finish.
   A transient failure can be retried from the same draft. If the reservation
   expires, the form can start a fresh draft. For rejected content, remove or
   replace the selected attachment.
4. Sign in at `http://127.0.0.1:7357/` as
   `owner@pawlink.example.test` using `PawLink-demo-only-7357`.
   In **Found Pet Reports**, choose **Play report video**. Check play, pause
   and seeking, then confirm the combined report produced a single Alert.

```powershell
node test/security/found-pet-photo-flow.mjs --video
```

## Security and resource limits

- The video occupies one reserved slot in the existing draft. The five-minute
  upload grant, 15-minute draft lifetime, generation-specific objects,
  quota accounting, Lost Mode/current-owner checks, one-time publication,
  deterministic Alert and cleanup all use the same transaction and object
  lifecycle as photos. Older photo drafts retain their original slot paths.
- Each probe or transcode runs as a suspended Windows child assigned to a Job
  Object before execution. The runner sets a 512 MiB job commit limit, 18
  seconds of user CPU per child, 23 seconds of wall time per invocation,
  and a one-process job. Node also enforces a timeout and output-buffer limit.
  One video normalizes at a time per emulator worker. FFmpeg uses one thread
  for the codec and filters, a single allocation cap and an output size bound.
  The grant is unavailable if the bounded worker cannot start.
- FFprobe verifies streams and packet timestamps in supported MP4/MOV or
  Matroska/WebM containers. The local input limit is 1080p, 60 fps, one video
  stream and at most one supported audio stream. FFmpeg only receives generated
  local file paths, with network protocols disabled and MOV external references
  disabled. The worker creates a bounded MP4 with H.264 and optional AAC, strips
  global and stream metadata and chapters, rechecks the output, and removes
  temporary files. A Windows Job Object limits resources; filesystem isolation
  for media decoders is a separate staging requirement. [Windows Job Objects](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects) · [FFprobe reference](https://ffmpeg.org/ffprobe.html)
- Owner playback authorizes before and after reading private bytes. Flutter
  Web creates a browser-only object URL with standard video controls and
  revokes it when the player is disposed. This local version downloads the
  bounded clip after the owner presses play. Production range-based
  retrieval, mobile device capture/playback, isolated decoding, queued time
  budgets, and ingress enforcement require staging verification. No public
  or persistent media URL is issued.
- The report card retains on-demand photo viewing. Automatic thumbnails
  should use separately generated small derivatives and the same owner
  check. Using full photo downloads as thumbnails would increase bandwidth,
  memory and callable traffic per report card.
