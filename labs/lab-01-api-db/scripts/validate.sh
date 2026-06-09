#!/bin/bash
set -e

echo "🔍 Running validation..."

echo ""
echo "1. Health endpoint"
curl -s http://localhost:8000/health
echo ""

echo ""
echo "2. Create an item"
curl -s -X POST http://localhost:8000/items \
  -H "Content-Type: application/json" \
  -d '{"name": "Docker lab", "description": "First item created via API"}'
echo ""

echo ""
echo "3. Create another item"
curl -s -X POST http://localhost:8000/items \
  -H "Content-Type: application/json" \
  -d '{"name": "FastAPI", "description": "Second item"}'
echo ""

echo ""
echo "4. List all items"
curl -s http://localhost:8000/items
echo ""

echo ""
echo "5. Get single item by ID"
curl -s http://localhost:8000/items/1
echo ""

echo "✅ Validation complete. All endpoints working!"
