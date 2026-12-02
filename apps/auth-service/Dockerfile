FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .

FROM node:22-alpine
WORKDIR /app
ARG APP_VERSION=0.1.0
ARG GIT_COMMIT=local
ARG BUILD_TIME=1970-01-01T00:00:00Z
ENV APP_VERSION=$APP_VERSION GIT_COMMIT=$GIT_COMMIT BUILD_TIME=$BUILD_TIME
COPY --from=build /app/package*.json ./
RUN npm ci --omit=dev
COPY --from=build /app/src ./src
USER node
EXPOSE 8001
CMD ["node","src/index.js"]
