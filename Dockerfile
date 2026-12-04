FROM node:24-bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends fp-compiler fp-units-fcl perl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY . .
RUN npm run build

CMD ["npm", "start"]
