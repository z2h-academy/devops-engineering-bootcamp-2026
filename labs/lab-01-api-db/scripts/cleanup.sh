#!/bin/bash
set -e

echo "🧹 Cleaning up lab stack..."
docker compose down -v
echo "✅ Containers, networks and volumes removed."
