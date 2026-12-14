#!/bin/bash
# Installs osTicket on SRV-UBUNTU (Ubuntu 24.04) with Apache, MariaDB and PHP.
# Run with sudo. Pass the database password as the first argument.
set -e

DB_PASS="$1"
if [ -z "$DB_PASS" ]; then
  echo "usage: sudo ./install-osticket.sh <db password>"
  exit 1
fi

apt-get update
apt-get install -y apache2 mariadb-server unzip curl \
  php php-mysql php-imap php-intl php-apcu php-gd php-mbstring php-xml php-curl php-zip

# database and user for osTicket
mysql -e "CREATE DATABASE IF NOT EXISTS osticket;"
mysql -e "CREATE USER IF NOT EXISTS 'osticket'@'localhost' IDENTIFIED BY '${DB_PASS}';"
mysql -e "GRANT ALL PRIVILEGES ON osticket.* TO 'osticket'@'localhost'; FLUSH PRIVILEGES;"

# grab the latest release zip from GitHub
cd /tmp
URL=$(curl -s https://api.github.com/repos/osTicket/osTicket/releases/latest \
  | grep browser_download_url | grep -o 'https://[^"]*\.zip' | head -n 1)
echo "downloading $URL"
curl -L -o osticket.zip "$URL"
rm -rf osticket && unzip -q osticket.zip -d osticket

rm -rf /var/www/html/*
cp -r osticket/upload/* /var/www/html/
cp /var/www/html/include/ost-sampleconfig.php /var/www/html/include/ost-config.php
chown -R www-data:www-data /var/www/html
chmod 0666 /var/www/html/include/ost-config.php

systemctl enable --now apache2 mariadb
systemctl restart apache2
echo "done, open http://192.168.50.20/setup/ to finish the web installer"
