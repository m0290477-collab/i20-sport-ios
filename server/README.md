# i20 relay

Zero-dependency Node 20 service (Docker). See header of `relay.js` for what it does.

## Deploy (as done on srv.irqus.com, 2026-11-28)
```bash
sudo mkdir -p /opt/i20-relay && sudo cp -r server/* server/.env.example /opt/i20-relay/
cd /opt/i20-relay && sudo cp .env.example .env && sudo chmod 600 .env   # leave APNS_* empty = APNs off
sudo docker compose -p i20-relay up -d --build
curl -s http://127.0.0.1:8787/health
```
nginx (inside the existing `server { listen 443 … srv.irqus.com }` block; keep the `map $http_upgrade $connection_upgrade` block):
```nginx
location /i20/ {
    proxy_pass http://127.0.0.1:8787/i20/;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $connection_upgrade;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_buffering off; proxy_cache off;
    proxy_read_timeout 3600s; proxy_send_timeout 3600s;
    client_max_body_size 32k;
}
```
Then `sudo nginx -t && sudo systemctl reload nginx`.

## Enable APNs later
Put `AuthKey_<KEYID>.p8` in `/opt/i20-relay/secrets/`, set `APNS_KEY_FILE=/secrets/AuthKey_<KEYID>.p8`, `APNS_KEY_ID`, `APNS_TEAM_ID` (and `APNS_ENV=development` for debug builds) in `.env`, then `sudo docker compose -p i20-relay up -d`. `/health` shows `"apns": true`.

## Endpoints (all under /i20/)
`GET /health` · `GET /events?leagues=a,b&party=CODE` (SSE) · `GET|POST /vote` · `POST /react` · `POST /register/activity` · `POST /register/device` · `GET /mc/find?date=YYYYMMDD&home=&away=` · `GET /mc/match?id=&live=1`

## Test
`node test.js`
