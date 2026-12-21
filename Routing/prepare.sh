#!/usr/bin/env bash
# Готує дані OSRM (MLD) з OpenStreetMap-екстракту. Потрібен лише Docker.
#   ./Routing/prepare.sh                      # Україна (Geofabrik, ~0.9 ГБ, підготовка кілька хвилин, потрібно ~8 ГБ RAM)
#   ./Routing/prepare.sh <url .osm.pbf>       # інший регіон, наприклад для швидкої перевірки
# Результат: Routing/data/map.osrm* — його читає сервіс osrm з docker-compose.dev.yml.
set -euo pipefail

URL="${1:-https://download.geofabrik.de/europe/ukraine-latest.osm.pbf}"
IMAGE="${OSRM_IMAGE:-ghcr.io/project-osrm/osrm-backend:latest}"
DATA_DIR="$(cd "$(dirname "$0")" && pwd)/data"

mkdir -p "$DATA_DIR"
rm -f "$DATA_DIR"/map.osrm*
echo "Завантаження $URL"
curl -fL --retry 3 -o "$DATA_DIR/map.osm.pbf" "$URL"

run() { docker run --rm -u "$(id -u):$(id -g)" -v "$DATA_DIR:/data" "$IMAGE" "$@"; }
run osrm-extract -p /opt/car.lua /data/map.osm.pbf
run osrm-partition /data/map.osrm
run osrm-customize /data/map.osrm
rm -f "$DATA_DIR/map.osm.pbf"
echo "Готово: $DATA_DIR/map.osrm*. Запуск: docker compose -f docker-compose.dev.yml --profile routing up osrm"
