# Optimized Multi-stage Dockerfile for Next.js
# Reduces image size by ~70% and improves build time

FROM node:20-alpine AS base
RUN apk add --no-cache libc6-compat openssl
WORKDIR /app

# Development dependencies for build
FROM base AS build-deps
# Herramientas para compilar módulos nativos (bcrypt) en Alpine/musl.
RUN apk add --no-cache python3 make g++
COPY package.json package-lock.json ./
RUN npm ci && \
    npm cache clean --force

# Rebuild the source code only when needed
FROM base AS builder
COPY --from=build-deps /app/node_modules ./node_modules
COPY . .

ENV NEXT_TELEMETRY_DISABLED=1
ENV NODE_ENV=production
# Next.js puede superar el heap por defecto (~2 GB) en proyectos grandes.
ENV NODE_OPTIONS="--max-old-space-size=3072"

# Generate Prisma Client
RUN npx prisma generate

# Build Next.js application with standalone output
RUN npm run build

# Image used only to run Prisma migrations against the database.
# It keeps the full node_modules (Prisma CLI included) and the migrations folder.
FROM base AS migrate
WORKDIR /app
COPY --from=build-deps /app/node_modules ./node_modules
COPY prisma ./prisma
COPY config ./config
COPY package.json ./
# El seed usa @prisma/client, así que generamos el cliente en esta imagen.
ARG DATABASE_URL="postgresql://user:pass@localhost:5432/db?schema=public"
RUN DATABASE_URL=$DATABASE_URL ./node_modules/.bin/prisma generate
CMD ["./node_modules/.bin/prisma", "migrate", "deploy"]

# Production image, copy all the files and run next
FROM base AS runner
WORKDIR /app

ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1
ENV PORT=3000
ENV HOSTNAME="0.0.0.0"

# Create non-root user
RUN addgroup --system --gid 1001 nodejs && \
    adduser --system --uid 1001 nextjs && \
    mkdir .next && \
    chown nextjs:nodejs .next

# Copy only necessary files from builder
COPY --from=builder --chown=nextjs:nodejs /app/public ./public
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static
COPY --from=builder --chown=nextjs:nodejs /app/prisma ./prisma
COPY --from=builder --chown=nextjs:nodejs /app/node_modules/.prisma ./node_modules/.prisma
COPY --from=builder --chown=nextjs:nodejs /app/package.json ./package.json

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD node -e "require('http').get('http://localhost:3000/api/health', (r) => {process.exit(r.statusCode === 200 ? 0 : 1)})"

USER nextjs

EXPOSE 3000

CMD ["node", "server.js"]
