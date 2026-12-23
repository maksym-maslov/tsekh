#!/bin/sh
set -eu

rm -f /etc/nginx/conf.d/default.conf /etc/nginx/conf.d/https.conf
cp /etc/nginx/tsekh/http.conf /etc/nginx/conf.d

if [ -r /etc/letsencrypt/live/office.tsekh.app/fullchain.pem ] && [ -r /etc/letsencrypt/live/office.tsekh.app/privkey.pem ]; then
    cp /etc/nginx/tsekh/https.conf /etc/nginx/conf.d
    echo "Certificate files are readable, so HTTPS mode is chosen"
else
    echo "Unable to read certificates, so HTTP mode is chosen"
fi
