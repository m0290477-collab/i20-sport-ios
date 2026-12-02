FROM node:20-alpine
WORKDIR /app
COPY package.json relay.js fmsb.js pindex.js b10.js b12.js b15.js b15hub.js b15derive.js b16perf.js b18sign.js b19media.js teamalias.js b22push.js b24i18n.js b24live.js b24cal.js b25thumb.js b26theme.js b29ids.js b30saudi.js b25pll.js b25racing.js b34wiki.js b34awards.js ./
ENV NODE_ENV=production HOST=0.0.0.0 PORT=8787 DATA_DIR=/data
RUN mkdir -p /data && chown node:node /data
USER node
EXPOSE 8787
HEALTHCHECK --interval=30s --timeout=5s CMD wget -qO- http://127.0.0.1:8787/health || exit 1
CMD ["node", "relay.js"]
