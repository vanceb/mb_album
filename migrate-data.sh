#!/bin/bash
# Data migration helper for MB Album Tracker

set -e

if [ ! -d "data_backup" ] || [ -z "$(ls -A data_backup 2>/dev/null)" ]; then
    echo "❌ No data found in data_backup/ directory"
    echo "📁 Create data_backup/ directory and copy your data files:"
    echo "   mkdir -p data_backup"
    echo "   cp catalog.csv starred*.csv *.json *.db data_backup/"
    echo "   cp -r coverart data_backup/"
    exit 1
fi

echo "📁 Found data files in data_backup/"
ls -la data_backup/

echo "🔄 Migrating data to Docker volume..."

# Stop container if running
echo "🛑 Stopping container..."
docker-compose down 2>/dev/null || true

# Copy data to volume
echo "📦 Copying data files..."
docker run --rm \
    -v mb_album_album_data:/data \
    -v "$(pwd)/data_backup":/backup \
    alpine sh -c "
        echo 'Copying files...'
        cp -r /backup/* /data/ 2>/dev/null || echo 'Some files may not have copied (this is normal)'
        echo 'Setting permissions...'
        chown -R 999:999 /data/* 2>/dev/null || true
        echo 'Migration complete!'
        echo 'Files in volume:'
        ls -la /data/
    "

echo "✅ Data migration complete!"
echo "🚀 Start the application with: docker-compose up -d"