#!/usr/bin/env bash
# تثبيت/تحديث موقع ميزانك على السيرفر (nginx + HTTPS). شغّله بمستخدم admin (مش root).
#   bash setup-mizank.sh          تثبيت أول مرة
#   bash setup-mizank.sh update   تحديث الملفات بس (بيتشغل تلقائي كل 5 دقايق)
set -e
DOMAIN="${MIZANK_DOMAIN:-aboessa.cc}"
REPO=git@github.com:eslam14/mizank-site.git
SRC="$HOME/mizank-site"
WEB=/var/www/mizank

update_files() {
  git -C "$SRC" pull -q --ff-only
  sudo mkdir -p "$WEB"
  sudo rsync -a --delete "$SRC/site/" "$WEB/"
  sudo chown -R www-data:www-data "$WEB"
  echo "✅ الملفات اتحدثت — النسخة: $(cat $WEB/version.json)"
}

if [ "$1" = "update" ]; then update_files; exit 0; fi

command -v nginx >/dev/null || { echo "❌ nginx مش متثبت. شغّل: sudo apt install -y nginx"; exit 1; }
sudo apt-get install -y rsync git >/dev/null 2>&1 || true

# مفتاح قراءة فقط للريبو الخاص
KEY="$HOME/.ssh/mizank_deploy"
if [ ! -f "$KEY" ]; then
  mkdir -p "$HOME/.ssh"; ssh-keygen -t ed25519 -N "" -f "$KEY" -C "mizank-server" >/dev/null
  echo "Host github-mizank
  HostName github.com
  User git
  IdentityFile $KEY
  IdentitiesOnly yes" >> "$HOME/.ssh/config"
  chmod 600 "$HOME/.ssh/config"
fi
ssh-keyscan -t ed25519 github.com >> "$HOME/.ssh/known_hosts" 2>/dev/null || true
REPO=git@github-mizank:eslam14/mizank-site.git

if [ ! -d "$SRC/.git" ]; then
  if ! git clone -q "$REPO" "$SRC" 2>/dev/null; then
    echo
    echo "🔑 أضف المفتاح ده في GitHub: ريبو mizank-site ← Settings ← Deploy keys ← Add deploy key (سيب Allow write متشالة):"
    echo
    cat "$KEY.pub"
    echo
    echo "وبعدها شغّل السكريبت تاني."
    exit 2
  fi
fi

update_files

CONF=/etc/nginx/sites-available/mizank
sudo tee "$CONF" >/dev/null <<NGX
server {
    listen 80;
    listen [::]:80;
    server_name $DOMAIN www.$DOMAIN;
    root $WEB;
    index index.html;
    gzip on;
    gzip_types text/html text/css application/javascript application/json image/svg+xml;
    location = /index.html   { add_header Cache-Control "no-cache"; }
    location = /sw.js        { add_header Cache-Control "no-cache"; }
    location = /version.json { add_header Cache-Control "no-store"; }
    location / { try_files \$uri \$uri/ /index.html; }
}
NGX
sudo ln -sf "$CONF" /etc/nginx/sites-enabled/mizank
sudo nginx -t
sudo systemctl reload nginx
echo "✅ nginx جاهز على http://$DOMAIN"

command -v certbot >/dev/null || sudo apt-get install -y certbot python3-certbot-nginx >/dev/null
sudo certbot --nginx -d "$DOMAIN" -d "www.$DOMAIN" --non-interactive --agree-tos --register-unsafely-without-email --redirect \
  || echo "⚠️ الشهادة ماتعملتش — اتأكد إن سجل DNS (A) للدومين و www بيشاور على السيرفر، وأعد تشغيل السكريبت."

cp "$0" "$HOME/setup-mizank.sh" 2>/dev/null || true
( crontab -l 2>/dev/null | grep -v mizank-update ; echo "*/5 * * * * bash $HOME/setup-mizank.sh update >/dev/null 2>&1 # mizank-update" ) | crontab -
echo "✅ خلصنا. افتح https://$DOMAIN"
