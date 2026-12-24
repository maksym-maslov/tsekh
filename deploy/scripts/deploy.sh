#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 || ! $1 =~ ^[0-9a-f]{40}$ ]]; then
  echo "usage: $0 SHA" >&2
  exit 2
fi

app_dir="${APP_DIR:-/opt/tsekh}"
cd "$app_dir"

export IMAGE_TAG="$1"

echo "Selected working directory: $app_dir"
docker compose -f compose.prod.yaml pull api nginx
docker compose -f compose.prod.yaml run --rm -T api python manage.py migrate --noinput
docker compose -f compose.prod.yaml up -d

url=https://office.tsekh.app/readyz
deadline=$((SECONDS + 60))
until [[ $(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url") == 200 ]]; do
  if (( SECONDS >= deadline )); then
    echo "$url did not answer 200 in 60 s" >&2
    exit 1
  fi
  sleep 2
done

sleep 5
for service in api nginx worker scheduler; do
  id=$(docker compose -f compose.prod.yaml ps -aq "$service")
  state=$(docker inspect -f '{{.State.Status}}' "$id")
  image=$(docker inspect -f '{{.Config.Image}}' "$id")
  restarts_count=$(docker inspect -f '{{.RestartCount}}' "$id")
  if [[ $state != running || $image != *":$IMAGE_TAG" || $restarts_count -gt 0 ]]; then
    echo "$service is $state, image: $image, restarts count: $restarts_count" >&2
    exit 1
  fi
done

old_image_tag=$(grep '^IMAGE_TAG=' .env | cut -d= -f2)

if [[ $IMAGE_TAG == "$old_image_tag" ]]; then
  echo "A new image tag is the same as old one, so .env won't be changed" >&2
  exit 0
fi

tmp=$(mktemp .env.XXXXXX)
grep -v -e '^IMAGE_TAG=' -e '^PREVIOUS_IMAGE_TAG=' .env > "$tmp"
echo "IMAGE_TAG=$IMAGE_TAG" >> "$tmp"
echo "PREVIOUS_IMAGE_TAG=$old_image_tag" >> "$tmp"
mv "$tmp" .env
