#!/bin/bash
set -e

echo "🚀 Deploying API + DB stack..."
docker compose up -d

echo "⏳ Waiting for API to be healthy..."
until curl -s -o /dev/null -w "%{http_code}" http://localhost:8000/health | grep -q 200; do
  sleep 2
done

echo "✅ API is ready at http://localhost:8000"
echo "   Health: http://localhost:8000/health"
echo "   Items:  http://localhost:8000/items"
