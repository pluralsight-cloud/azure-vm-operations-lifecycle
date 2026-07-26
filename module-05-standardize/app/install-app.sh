#!/usr/bin/env bash
# install-app.sh — install the Globomantics LOB application on this VM.
#
# Runs IN-GUEST (via `az vm run-command` / Invoke-AzVMRunCommand), so it is
# self-contained: every file it needs is written inline. It sets up
#   • a small FastAPI API as a systemd service, bound to 127.0.0.1:8000
#   • nginx on port 80 as a reverse proxy in front of the API, plus a static
#     browser frontend that calls the API
#   • real /health and /api/message endpoints, and the /version marker file that
#     04-version-images rewrites when it bumps the baseline
#
# This replaces Module 1's placeholder health page with the actual workload,
# BEFORE the VM is captured into the golden image — so every successor boots
# running the real application. Idempotent; safe to re-run.
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
apt-get update
# nginx serves port 80; python3-venv builds the API's isolated environment;
# mokutil is used by this module's Secure Boot check, so bake it in now too.
apt-get install -y nginx python3-venv python3-pip mokutil

# Dedicated unprivileged system account the API runs as.
id globomantics >/dev/null 2>&1 || \
  useradd --system --no-create-home --shell /usr/sbin/nologin globomantics

# --- API code -------------------------------------------------------------
install -d -o globomantics -g globomantics /opt/globomantics
cat > /opt/globomantics/main.py <<'PY'
from fastapi import FastAPI

app = FastAPI(title="Globomantics LOB API")


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/api/message")
def message():
    return {"message": "Hello from the Globomantics LOB API"}
PY

# Isolated Python environment with FastAPI + a production ASGI server.
python3 -m venv /opt/globomantics/venv
/opt/globomantics/venv/bin/pip install --upgrade pip
/opt/globomantics/venv/bin/pip install fastapi "uvicorn[standard]"
chown -R globomantics:globomantics /opt/globomantics

# --- systemd unit: API on localhost only, never exposed directly ----------
cat > /etc/systemd/system/globomantics-api.service <<'UNIT'
[Unit]
Description=Globomantics LOB API (FastAPI)
After=network.target

[Service]
User=globomantics
Group=globomantics
WorkingDirectory=/opt/globomantics
ExecStart=/opt/globomantics/venv/bin/uvicorn main:app --host 127.0.0.1 --port 8000
Restart=always

[Install]
WantedBy=multi-user.target
UNIT

# --- Frontend: a page that calls the API from the browser -----------------
cat > /var/www/html/index.html <<'HTML'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <title>Globomantics LOB</title>
  </head>
  <body>
    <h1>Globomantics LOB</h1>
    <p>API says: <span id="msg">loading&hellip;</span></p>
    <script>
      fetch("/api/message")
        .then((r) => r.json())
        .then((d) => {
          document.getElementById("msg").textContent = d.message;
        })
        .catch(() => {
          document.getElementById("msg").textContent = "API unreachable";
        });
    </script>
  </body>
</html>
HTML

# Version marker nginx serves at /version. 04-version-images rewrites this file to
# bump the baseline — keeping it a plain file preserves that demo mechanic.
echo 'baseline=1.0.0' > /var/www/html/version

# --- nginx: static frontend + reverse proxy to the API --------------------
cat > /etc/nginx/sites-available/globomantics <<'NGINX'
server {
    listen 80 default_server;
    root /var/www/html;
    index index.html;

    location = /version { default_type text/plain; }
    location = /health  { proxy_pass http://127.0.0.1:8000/health; }
    location /api/      { proxy_pass http://127.0.0.1:8000/api/; }
    location /          { try_files $uri $uri/ =404; }
}
NGINX
ln -sf /etc/nginx/sites-available/globomantics /etc/nginx/sites-enabled/globomantics
rm -f /etc/nginx/sites-enabled/default

# --- enable + start -------------------------------------------------------
systemctl daemon-reload
systemctl enable --now globomantics-api
nginx -t
systemctl reload nginx

echo "Globomantics LOB app installed: nginx :80 -> FastAPI 127.0.0.1:8000"
