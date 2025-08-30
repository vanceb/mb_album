# Docker Deployment Guide

This guide explains how to deploy the MusicBrainz Album Tracker using Docker.

## Quick Start

1. **Clone and navigate to the repository:**
   ```bash
   git clone <your-repo>
   cd mb_album
   ```

2. **Create environment file:**
   ```bash
   cp .env.example .env
   # Edit .env with your Spotify credentials and Docker settings
   ```

3. **Build and run:**
   ```bash
   docker-compose up -d
   ```

4. **Access the application:**
   - Application: http://localhost:8000
   - Health check: http://localhost:8000/health

## Configuration

### Required Environment Variables

- `SPOTIFY_CLIENT_SECRET`: Your Spotify API client secret
- `SPOTIFY_REDIRECT_URI`: OAuth redirect URI (must match Spotify app settings)

### Optional Environment Variables

- `WORKERS`: Number of gunicorn workers (default: 4)
- `LOG_LEVEL`: Logging level (default: info)
- `TIMEOUT`: Request timeout in seconds (default: 120)

## Data Persistence

All application data is stored in the `album_data` Docker volume:

- **Database**: `barcode_queue.db`
- **CSV files**: `catalog.csv`, `starred.csv`, etc.
- **Cover art**: `coverart/` directory
- **Cached data**: `shared_data/` directory
- **Backups**: `starred_backups/` directory

### Volume Management

**View volume location:**
```bash
docker volume inspect mb_album_album_data
```

**Backup data:**
```bash
docker run --rm -v mb_album_album_data:/data -v $(pwd)/backup:/backup alpine tar czf /backup/album_data_$(date +%Y%m%d_%H%M%S).tar.gz -C /data .
```

**Restore data:**
```bash
docker run --rm -v mb_album_album_data:/data -v $(pwd)/backup:/backup alpine tar xzf /backup/album_data_YYYYMMDD_HHMMSS.tar.gz -C /data
```

## Production Deployment

### With Reverse Proxy (Recommended)

**Caddy configuration:**
```caddyfile
your-domain.com {
    reverse_proxy localhost:8000
}
```

**Nginx configuration:**
```nginx
server {
    listen 80;
    server_name your-domain.com;
    location / {
        proxy_pass http://localhost:8000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

### Production Environment Variables

```bash
# Production .env example
SPOTIFY_CLIENT_SECRET=your_production_secret
SPOTIFY_REDIRECT_URI=https://albums.yourdomain.com/spotify/callback
WORKERS=8
LOG_LEVEL=warning
TIMEOUT=60
```

## Monitoring

### Health Checks

The application includes built-in health checks:
- Endpoint: `/health`
- Checks data directory accessibility
- Returns JSON status

### Logs

**View application logs:**
```bash
docker-compose logs -f mb-album-tracker
```

**View specific log lines:**
```bash
docker-compose logs --tail=100 mb-album-tracker
```

## Troubleshooting

### Container won't start
- Check environment variables in `.env`
- Verify Spotify credentials are correct
- Check logs: `docker-compose logs mb-album-tracker`

### Data not persisting
- Verify volume mount: `docker volume ls`
- Check container user permissions
- Ensure `/data` directory exists and is writable

### Spotify authentication fails
- Verify `SPOTIFY_REDIRECT_URI` matches exactly in Spotify app settings
- Ensure domain/port in redirect URI matches how users access the app
- Check that `SPOTIFY_CLIENT_SECRET` is set correctly

## Development

### Local Development with Docker

```bash
# Build and run in development mode
docker-compose -f docker-compose.yml -f docker-compose.dev.yml up

# Rebuild after code changes
docker-compose build --no-cache
```

### Debugging

```bash
# Execute shell in running container
docker-compose exec mb-album-tracker /bin/bash

# View container filesystem
docker-compose exec mb-album-tracker ls -la /data
```

## Updates

To update the application:

1. **Pull latest code:**
   ```bash
   git pull
   ```

2. **Rebuild and restart:**
   ```bash
   docker-compose down
   docker-compose build --no-cache
   docker-compose up -d
   ```

Data in the volume will persist across updates.