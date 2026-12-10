# Build stage: compile the React app into static files.
FROM node:22-alpine@sha256:2dcba0c1231f6aeb65339ab6c76a46f4c1e5f697de5a48243abdcbf50edbc498 AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
ARG APP_VERSION=0.1.0
ARG GIT_COMMIT=local
RUN VITE_APP_VERSION="$APP_VERSION" VITE_GIT_COMMIT="$GIT_COMMIT" npm run build

# Final stage: nginx 1.31.7 (mainline), unprivileged, on Alpine, pinned by digest.
# Mainline, because the stable image still had nginx 1.30.6 with known Critical flaws.
FROM nginxinc/nginx-unprivileged:mainline-alpine@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e
# The base image was built before some Alpine and nginx security fixes were released.
# Install those fixes as root, then switch back to the unprivileged user below.
USER root
RUN apk upgrade --no-cache
ARG APP_VERSION=0.1.0
ARG GIT_COMMIT=local
ARG BUILD_TIME=1970-01-01T00:00:00Z
ENV APP_VERSION=$APP_VERSION GIT_COMMIT=$GIT_COMMIT BUILD_TIME=$BUILD_TIME
LABEL org.opencontainers.image.title="flynest-web" \
      org.opencontainers.image.source="https://github.com/SujoySadhu/FlyNest" \
      org.opencontainers.image.revision=$GIT_COMMIT \
      org.opencontainers.image.version=$APP_VERSION \
      org.opencontainers.image.created=$BUILD_TIME
COPY --from=build /app/dist /usr/share/nginx/html
COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY --chmod=755 nginx/15-local-proxy.envsh /docker-entrypoint.d/
USER 101
EXPOSE 8080
