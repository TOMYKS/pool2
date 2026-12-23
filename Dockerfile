FROM node:24-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 libx11-6 libxcursor1 libxinerama1 libxrandr2 libxi6 libasound2 libgl1 \
 && rm -rf /var/lib/apt/lists/*
ARG GODOT_VERSION=4.7.1-stable
RUN curl -fsSL --retry 3 "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" -o /tmp/godot.zip \
 && unzip -q /tmp/godot.zip -d /tmp && mv "/tmp/Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot \
 && chmod 755 /usr/local/bin/godot && rm /tmp/godot.zip && godot --version
WORKDIR /srv
RUN npm install --omit=dev --no-audit --no-fund postgres@3.4.7
WORKDIR /srv/pool
COPY --chown=node:node . .
RUN chown node:node /srv/pool
USER node
RUN POOL_BUILD=server node deploy/prepare.mjs
RUN godot --headless --import --single-threaded-scene --quiet && godot --headless --check-only --script res://online/servidor.gd
EXPOSE 10000
CMD ["node","deploy/server.mjs"]
