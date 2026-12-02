FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
ARG APP_VERSION=0.1.0
ARG GIT_COMMIT=local
RUN VITE_APP_VERSION="$APP_VERSION" VITE_GIT_COMMIT="$GIT_COMMIT" npm run build
FROM nginxinc/nginx-unprivileged:1.27-alpine
ARG APP_VERSION=0.1.0
ARG GIT_COMMIT=local
ARG BUILD_TIME=1970-01-01T00:00:00Z
ENV APP_VERSION=$APP_VERSION GIT_COMMIT=$GIT_COMMIT BUILD_TIME=$BUILD_TIME
COPY --from=build /app/dist /usr/share/nginx/html
COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY --chmod=755 nginx/15-local-proxy.envsh /docker-entrypoint.d/
USER 101
EXPOSE 8080
