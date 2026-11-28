FROM node:24-bookworm-slim AS node

FROM mcr.microsoft.com/dotnet/sdk:10.0.404-noble

# Outils Linux de base
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
    ca-certificates curl git gnupg jq less nano procps ripgrep unzip \
    && rm -rf /var/lib/apt/lists/*

# GitHub CLI et Azure CLI
RUN mkdir -p /etc/apt/keyrings \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o /etc/apt/keyrings/githubcli.gpg \
    && curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor -o /etc/apt/keyrings/microsoft.gpg \
    && chmod go+r /etc/apt/keyrings/*.gpg \
    && echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/githubcli.gpg] https://cli.github.com/packages stable main" > /etc/apt/sources.list.d/github-cli.list \
    && echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/azure-cli/ noble main" > /etc/apt/sources.list.d/azure-cli.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends gh azure-cli \
    && rm -rf /var/lib/apt/lists/*

# Node et npm
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
    && npm install -g npm@11.6.2

# Chromium pour Playwright (meme version que votre package.json)
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright
RUN npx --yes playwright@1.63.0 install --with-deps chromium \
    && rm -rf /root/.npm /var/lib/apt/lists/*

# Outil Entity Framework
RUN dotnet tool install dotnet-ef --version 10.0.9 --tool-path /opt/dotnet-tools

ENV PATH="/opt/dotnet-tools:${PATH}" \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_SKIP_WORKLOAD_INTEGRITY_CHECK=1

# Agents de code : installes seulement si leur fichier agents/*.yaml est active
ARG COPILOT_CLI_VERSION=""
RUN if [ -n "$COPILOT_CLI_VERSION" ]; then npm install -g "@github/copilot@$COPILOT_CLI_VERSION" && rm -rf /root/.npm; fi

ARG CLAUDE_CODE_VERSION=""
RUN if [ -n "$CLAUDE_CODE_VERSION" ]; then npm install -g "@anthropic-ai/claude-code@$CLAUDE_CODE_VERSION" && rm -rf /root/.npm; fi

# Utilisateur ordinaire, sans sudo
RUN useradd --create-home --shell /bin/bash dev \
    && mkdir /workspace \
    && chown dev:dev /workspace

USER dev
WORKDIR /workspace
CMD ["sleep", "infinity"]
