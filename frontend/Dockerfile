# syntax=docker/dockerfile:1

# ---- deps: install locked packages with pnpm ----
FROM node:22-slim AS deps
ENV PNPM_HOME=/pnpm PATH="/pnpm:$PATH"
RUN npm install -g pnpm@10.34.10
WORKDIR /app
COPY package.json pnpm-lock.yaml ./
RUN --mount=type=cache,target=/pnpm/store pnpm install --frozen-lockfile

# ---- dev: Vite dev server, source mounted by Compose ----
FROM deps AS dev
RUN chown -R node:node /app
USER node
EXPOSE 5173
CMD ["pnpm", "dev"]

# ---- build: static bundle; served by the Nginx image from day 3 ----
FROM deps AS build
COPY . .
ARG VITE_SENTRY_DSN
ARG VITE_SENTRY_RELEASE
RUN pnpm build

FROM nginx:1.30 AS prod
RUN sed -i 's|^pid .*|pid /tmp/nginx.pid;|' /etc/nginx/nginx.conf \
    && grep -q '^pid /tmp/nginx.pid' /etc/nginx/nginx.conf \
    && chown 101:101 /etc/nginx/conf.d /var/cache/nginx
USER 101
COPY --from=build /app/dist/ /usr/share/nginx/html/
