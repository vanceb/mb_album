#!/bin/bash
# Quick deployment script for Raspberry Pi

set -e

echo "🚀 Deploying MB Album Tracker on Raspberry Pi..."

# Check if we're in the right directory
if [ ! -f "docker-compose.yml" ]; then
    echo "❌ docker-compose.yml not found. Are you in the right directory?"
    exit 1
fi

# Modify docker-compose.yml to build locally
echo "📝 Configuring for local build..."
if grep -q "image: vanceb/mb-album" docker-compose.yml; then
    sed -i 's/image: vanceb\/mb-album:latest/# image: vanceb\/mb-album:latest/' docker-compose.yml
    sed -i 's/#build: \./build: ./' docker-compose.yml
    echo "✅ Configured to build locally"
fi

# Check for .env file
if [ ! -f .env ]; then
    echo "📝 Creating .env from template..."
    cp .env.example .env
    echo "⚠️  Please edit .env file with your Spotify credentials!"
    echo "   Required: SPOTIFY_CLIENT_SECRET and SPOTIFY_REDIRECT_URI"
    echo ""
    read -p "Press Enter to continue after editing .env, or Ctrl+C to exit..."
fi

# Start building and deployment
echo "🔨 Building application (this may take 10-20 minutes on Pi)..."
docker-compose build

echo "🚀 Starting application..."
docker-compose up -d

echo ""
echo "✅ Deployment complete!"
echo "🌐 Application available at: http://$(hostname -I | awk '{print $1}' | tr -d ' '):8000"
echo "📋 Check status: docker-compose ps"
echo "📊 View logs: docker-compose logs -f"
echo "🔄 To restart: docker-compose restart"
echo "🛑 To stop: docker-compose down"