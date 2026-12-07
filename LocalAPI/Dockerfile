FROM node:22-alpine

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci --omit=dev

COPY server.js ./

ENV NODE_ENV=production
ENV HOST=0.0.0.0
ENV PORT=3000
ENV ENABLE_RANDOM_CN_IP=true

EXPOSE 3000

CMD ["node", "server.js"]
