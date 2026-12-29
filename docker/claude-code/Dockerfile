FROM node:22-bookworm

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
  && rm -rf /var/lib/apt/lists/* \
  && mkdir -p /home/node/.claude /home/node/.local \
  && chown -R node:node /home/node/.claude /home/node/.local

ENV PATH="/home/node/.local/bin:${PATH}"
ENV CLAUDE_CONFIG_DIR="/home/node/.claude"

USER node
RUN curl -fsSL https://claude.ai/install.sh | bash

WORKDIR /workspace
CMD ["claude"]
