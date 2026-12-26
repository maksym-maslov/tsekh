#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 || ! $1 =~ ^[0-9a-f]{40}$ ]]; then
  echo "usage: $0 SHA" >&2
  exit 2
fi

new_image_tag="$1"

app_dir="${APP_DIR:-/opt/tsekh}"
cd "$app_dir"
echo "Selected working directory: $app_dir"

export IMAGE_TAG="$new_image_tag"

old_image_tag=$(grep '^IMAGE_TAG=' .env | cut -d= -f2)

docker compose -f compose.prod.yaml pull api nginx

if ! docker compose -f compose.prod.yaml run --rm -T nginx nginx -t ; then
  echo "Nginx config test failed" >&2
  exit 1
fi

docker compose -f compose.prod.yaml run --rm -T api python manage.py migrate --noinput

full_check() {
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
}

rollback() {
  export IMAGE_TAG="$old_image_tag"
  echo "The rollback to image tag $IMAGE_TAG is starting..." >&2
  docker compose -f compose.prod.yaml up -d
  full_check
  echo "Deploy of the new SHA failed, so the old SHA is running again" >&2
}

if [[ $IMAGE_TAG != "$old_image_tag" ]]; then
  trap rollback EXIT
fi

docker compose -f compose.prod.yaml up -d
full_check

trap - EXIT

if [[ $IMAGE_TAG == "$old_image_tag" ]]; then
  echo "A new image tag is the same as old one, so .env won't be changed" >&2
  exit 0
fi

tmp=$(mktemp .env.XXXXXX)
grep -v -e '^IMAGE_TAG=' -e '^PREVIOUS_IMAGE_TAG=' .env > "$tmp"
echo "IMAGE_TAG=$IMAGE_TAG" >> "$tmp"
echo "PREVIOUS_IMAGE_TAG=$old_image_tag" >> "$tmp"
mv "$tmp" .env
