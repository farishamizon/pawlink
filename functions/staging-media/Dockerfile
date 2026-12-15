FROM debian:bookworm-slim AS launcher
RUN apt-get update && apt-get install -y --no-install-recommends gcc libc6-dev libseccomp-dev && rm -rf /var/lib/apt/lists/*
COPY staging-media/decoder-launcher.c /src/decoder-launcher.c
RUN gcc -Werror -Wall -Wextra -O2 /src/decoder-launcher.c -lseccomp -o /decoder-launcher

FROM node:24-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg libseccomp2 util-linux && rm -rf /var/lib/apt/lists/*
COPY --from=launcher /decoder-launcher /usr/local/bin/decoder-launcher
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY found-pet-image.js found-pet-video.js ./
COPY staging-media/ staging-media/
ENV UV_THREADPOOL_SIZE=1
USER node
CMD ["node", "staging-media/server.js"]
