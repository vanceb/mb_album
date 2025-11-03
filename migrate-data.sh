#!/bin/bash
# Data migration helper for MB Album Tracker
# Usage: ./migrate-data.sh [backup|restore]

set -e

ARCHIVE_NAME="album-data.tgz"

show_usage() {
    echo "Usage: $0 [backup|restore]"
    echo ""
    echo "Commands:"
    echo "  backup   - Create ${ARCHIVE_NAME} with all data files"
    echo "  restore  - Deploy ${ARCHIVE_NAME} to Docker volume"
    echo ""
    echo "Examples:"
    echo "  ./migrate-data.sh backup    # Creates archive from current directory"
    echo "  ./migrate-data.sh restore   # Deploys archive to Docker production"
    exit 1
}

backup_data() {
    echo "📦 Creating backup archive..."

    # List of files/directories to backup
    FILES_TO_BACKUP=(
        "catalog.csv"
        "starred.csv"
        "starred_albums.csv"
        "manual_barcode.csv"
        "no_coverart.csv"
        "barcode_tracks.json"
        "barcode_queue.db"
        "barcode_queue.db-shm"
        "barcode_queue.db-wal"
        "coverart"
        "shared_data"
    )

    # Build list of files that actually exist
    EXISTING_FILES=()
    for file in "${FILES_TO_BACKUP[@]}"; do
        if [ -e "$file" ]; then
            EXISTING_FILES+=("$file")
            echo "  ✓ Found: $file"
        else
            echo "  ⚠ Missing: $file (skipping)"
        fi
    done

    if [ ${#EXISTING_FILES[@]} -eq 0 ]; then
        echo "❌ No data files found to backup!"
        exit 1
    fi

    # Create the archive
    echo ""
    echo "📦 Creating ${ARCHIVE_NAME}..."
    echo "   (This may take a while for large coverart directories...)"
    tar czf "${ARCHIVE_NAME}" "${EXISTING_FILES[@]}" || {
        echo "❌ Failed to create archive"
        exit 1
    }

    # Show results
    ARCHIVE_SIZE=$(du -h "${ARCHIVE_NAME}" | cut -f1)
    echo ""
    echo "✅ Backup complete!"
    echo "📦 Archive: ${ARCHIVE_NAME}"
    echo "📊 Size: ${ARCHIVE_SIZE}"
    echo ""
    echo "💡 Next steps:"
    echo "   1. Transfer ${ARCHIVE_NAME} to your production system"
    echo "   2. Run: ./migrate-data.sh restore"
}

restore_data() {
    echo "🔄 Restoring data from archive..."

    # Check if archive exists
    if [ ! -f "${ARCHIVE_NAME}" ]; then
        echo "❌ Archive not found: ${ARCHIVE_NAME}"
        echo "💡 Make sure you've transferred the backup file to this directory"
        exit 1
    fi

    # Show archive info
    ARCHIVE_SIZE=$(du -h "${ARCHIVE_NAME}" | cut -f1)
    echo "📦 Archive: ${ARCHIVE_NAME} (${ARCHIVE_SIZE})"
    echo ""

    # List contents
    echo "📋 Archive contents:"
    tar tzf "${ARCHIVE_NAME}" | head -20
    echo ""

    # Stop container if running
    echo "🛑 Stopping Docker containers..."
    docker-compose down 2>/dev/null || true
    echo ""

    # Create temporary directory for extraction
    TEMP_DIR=$(mktemp -d)
    echo "📂 Extracting to temporary directory..."
    tar xzf "${ARCHIVE_NAME}" -C "${TEMP_DIR}"

    # Determine the correct volume name
    # Try to detect from running container first
    VOLUME_NAME=$(docker inspect mb-album-tracker 2>/dev/null | grep -o '"Name": "[^"]*album_data"' | head -1 | cut -d'"' -f4)

    # If no running container, check what volumes exist
    if [ -z "$VOLUME_NAME" ]; then
        if docker volume ls | grep -q "mb_album_album_data"; then
            VOLUME_NAME="mb_album_album_data"
        elif docker volume ls | grep -q "mb-album_album_data"; then
            VOLUME_NAME="mb-album_album_data"
        else
            # Default to directory-based name
            VOLUME_NAME="mb_album_album_data"
            echo "⚠️  No existing volume found, will create: $VOLUME_NAME"
        fi
    fi

    echo "📦 Deploying to Docker volume: $VOLUME_NAME"
    docker run --rm \
        -v ${VOLUME_NAME}:/data \
        -v "${TEMP_DIR}":/backup \
        alpine sh -c "
            echo 'Copying files to volume...'
            cp -r /backup/* /data/ 2>/dev/null || echo 'Some files may not have copied'
            echo 'Setting permissions...'
            chown -R 999:999 /data/* 2>/dev/null || true
            echo ''
            echo 'Files in Docker volume:'
            ls -lah /data/ | head -20
        "

    # Cleanup
    rm -rf "${TEMP_DIR}"

    echo ""
    echo "✅ Restore complete!"
    echo "🚀 Start the application with: docker-compose up -d"
}

# Main script
case "${1:-}" in
    backup)
        backup_data
        ;;
    restore)
        restore_data
        ;;
    *)
        show_usage
        ;;
esac
