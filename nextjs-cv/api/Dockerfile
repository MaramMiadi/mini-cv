FROM node:22-alpine AS base
WORKDIR /app
RUN apk upgrade --no-cache && apk add --no-cache openssl

FROM base AS build
COPY package.json package-lock.json ./
COPY prisma ./prisma
RUN --mount=type=cache,target=/root/.npm npm ci --omit=dev --no-audit \
    && ./node_modules/.bin/prisma generate

FROM base AS runtime
ENV NODE_ENV=production PORT=4000
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx
COPY --from=build --chown=node:node /app /app
COPY --chown=node:node src ./src
USER node
EXPOSE 4000
CMD ["sh","-ec","./node_modules/.bin/prisma migrate deploy && exec node src/server.js"]
