# MB Album Tracker - Deployment Guide

Complete guide for deploying MB Album Tracker from development to production using Docker.

## Table of Contents

- [Quick Start](#quick-start)
- [Prerequisites](#prerequisites)
- [Deployment Workflow](#deployment-workflow)
- [Detailed Instructions](#detailed-instructions)
- [Configuration](#configuration)
- [Data Management](#data-management)
- [Monitoring and Maintenance](#monitoring-and-maintenance)
- [Troubleshooting](#troubleshooting)
- [Architecture Notes](#architecture-notes)

---

## Quick Start

For experienced users, here's the TL;DR:

### Development System
```bash
# Create data backup
./deploy.sh backup
# Creates: album-data.tgz (transfer this to production)
```

### Production System (First Time)
```bash
# Setup system dependencies
./deploy.sh init-remote

# Deploy application
./deploy.sh deploy
# Builds image, restores data, starts application
```

### Production System (Updates)
```bash
git pull
./deploy.sh update
```

---

## Prerequisites

### Development System
- Existing MB Album Tracker installation with data
- `deploy.sh` and `migrate-data.sh` scripts
- Git repository clone

### Production System
- Linux system (Ubuntu/Debian, Raspberry Pi OS, etc.)
- Internet connection
- At least 2GB free disk space
- At least 1GB free RAM (2GB+ recommended for Raspberry Pi)
- sudo access

### Required Information
- Spotify API credentials (Client ID and Secret)
- Domain name or IP address for access
- SSH access to production system (for file transfer)

---

## Deployment Workflow

```
┌─────────────────┐
│  Dev System     │
│  ./deploy.sh    │ 1. Create backup (album-data.tgz)
│  backup         │
└────────┬────────┘
         │
         ▼
   [Transfer File]  2. scp/rsync/USB to production
         │
         ▼
┌─────────────────┐
│  Prod System    │
│  ./deploy.sh    │ 3. Setup dependencies (first time only)
│  init-remote    │
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│  ./deploy.sh    │ 4. Build + Deploy + Restore Data
│  deploy         │
└────────┬────────┘
         │
         ▼
  [App Running!]   5. Access at http://server-ip:8000
```

---

## Detailed Instructions

### Step 1: Backup Data from Development

On your development system where MB Album Tracker is currently running:

```bash
# Navigate to project directory
cd /path/to/mb_album

# Create backup archive
./deploy.sh backup
```

This creates `album-data.tgz` containing:
- `catalog.csv` - Album catalog
- `barcode_queue.db` - Processing queue and state
- `barcode_tracks.json` - Track listings
- `starred.csv`, `starred_albums.csv` - User favorites
- `coverart/` - All album cover art
- `shared_data/` - Cached API responses

**Expected output:**
```
ℹ Creating data backup...
  ✓ Found: catalog.csv
  ✓ Found: coverart
  ... (other files) ...
📦 Creating album-data.tgz...
✓ Backup complete!
ℹ Archive: album-data.tgz (953M)
```

### Step 2: Transfer Archive to Production

Transfer `album-data.tgz` and deployment scripts to your production system:

**Option A: SCP (over network)**
```bash
scp album-data.tgz deploy.sh migrate-data.sh user@prod-server:/home/user/
```

**Option B: Git + Archive**
```bash
# On production system
git clone https://github.com/yourusername/mb_album.git
cd mb_album

# Then transfer just the data archive
# (from dev) scp album-data.tgz user@prod-server:/home/user/mb_album/
```

**Option C: USB Drive** (for air-gapped systems)
```bash
# Copy to USB
cp album-data.tgz /media/usb/

# On prod, copy from USB
cp /media/usb/album-data.tgz ~/mb_album/
```

### Step 3: Setup Production System

**First time only** - Install Docker and dependencies:

```bash
# On production system
cd /path/to/mb_album

# Install Docker, Docker Compose, and dependencies
./deploy.sh init-remote
```

This will:
- Update system packages
- Install Docker (official method)
- Install Docker Compose
- Install utilities (git, curl, htop, etc.)
- Add your user to docker group
- Check disk space

**After init-remote completes:**
- Log out and back in (or run `newgrp docker`)
- This activates your docker group membership

### Step 4: Configure Environment

Create your `.env` file with Spotify credentials:

```bash
# Copy example file
cp .env.example .env

# Edit with your credentials
nano .env
```

Required settings in `.env`:
```bash
# Spotify API Credentials (get from https://developer.spotify.com)
SPOTIFY_CLIENT_SECRET=your_secret_here

# Redirect URI must match your Spotify app settings
SPOTIFY_REDIRECT_URI=http://your-server-ip:8000/spotify/callback

# Optional: Performance tuning
WORKERS=4                    # Gunicorn workers (adjust for your CPU)
LOG_LEVEL=info              # Logging: debug, info, warning, error
TIMEOUT=120                 # Request timeout in seconds
```

### Step 5: Deploy Application

Deploy the application (builds image, restores data, starts container):

```bash
./deploy.sh deploy
```

This will:
1. Check for Docker and docker-compose
2. Create `docker-compose.override.yml` for local builds
3. Build Docker image for your architecture (10-20 min on Raspberry Pi)
4. Restore data from `album-data.tgz`
5. Start the application

**Expected output:**
```
ℹ Deploying MB Album Tracker...
✓ docker-compose.override.yml created
ℹ Building Docker image...
⚠ This may take 10-20 minutes on slower systems...
[Docker build output...]
✓ Build complete!
ℹ Found album-data.tgz - restoring data...
✓ Deployment complete!

ℹ Application URLs:
  - Local: http://localhost:8000
  - Network: http://192.168.1.100:8000
```

### Step 6: Verify Deployment

Check that everything is running:

```bash
# Check container status
docker-compose ps

# View logs
docker-compose logs -f

# Test health endpoint
curl http://localhost:8000/health
```

Access the application:
- Local: http://localhost:8000
- Network: http://[SERVER-IP]:8000

---

## Configuration

### Environment Variables

Full list of available environment variables:

```bash
# Required
SPOTIFY_CLIENT_SECRET=your_secret_here
SPOTIFY_REDIRECT_URI=http://your-domain.com:8000/spotify/callback

# Optional - Application
DATA_PATH=/data                    # Docker volume mount (don't change)
PORT=8000                          # Application port

# Optional - Gunicorn (Web Server)
WORKERS=4                          # Number of worker processes
LOG_LEVEL=info                     # Logging verbosity
TIMEOUT=120                        # Request timeout (seconds)
MAX_REQUESTS=1000                  # Restart workers after N requests
MAX_REQUESTS_JITTER=100            # Randomize restart timing

# Optional - Docker Resource Limits (in docker-compose.yml)
# cpus: '2.0'                      # Max CPU cores
# memory: 1G                       # Max memory
```

### Recommended Settings by System

**Raspberry Pi 4 (4GB RAM):**
```bash
WORKERS=2
TIMEOUT=180
LOG_LEVEL=warning
```

**Raspberry Pi 4 (8GB RAM):**
```bash
WORKERS=4
TIMEOUT=120
LOG_LEVEL=info
```

**Standard Server (4+ cores, 8GB+ RAM):**
```bash
WORKERS=8
TIMEOUT=60
LOG_LEVEL=warning
```

### Custom Port

To run on a different port:

1. Edit `docker-compose.yml`:
```yaml
ports:
  - "8080:8000"  # Host:Container
```

2. Update `.env`:
```bash
SPOTIFY_REDIRECT_URI=http://your-domain.com:8080/spotify/callback
```

3. Update Spotify Developer Console with new redirect URI

---

## Data Management

### Backup Production Data

Create a backup of your running production system:

```bash
./deploy.sh backup
```

Store backups securely and regularly!

### Restore Data

Restore from a backup archive:

```bash
# Stop application
docker-compose down

# Copy archive to current directory
cp /path/to/backup/album-data.tgz .

# Restore
./deploy.sh restore-data

# Start application
docker-compose up -d
```

### Manual Data Access

Access data in Docker volume:

```bash
# List files
docker-compose exec mb-album-tracker ls -la /data

# Copy file from container
docker cp mb-album-tracker:/data/catalog.csv ./catalog-backup.csv

# Copy file to container
docker cp ./new-data.csv mb-album-tracker:/data/
```

### Volume Management

```bash
# List volumes
docker volume ls

# Inspect volume location
docker volume inspect mb_album_album_data

# Backup volume directly
docker run --rm \
  -v mb_album_album_data:/data \
  -v $(pwd):/backup \
  alpine tar czf /backup/volume-backup.tar.gz -C /data .

# Restore volume directly
docker run --rm \
  -v mb_album_album_data:/data \
  -v $(pwd):/backup \
  alpine tar xzf /backup/volume-backup.tar.gz -C /data
```

---

## Monitoring and Maintenance

### Viewing Logs

```bash
# Follow logs in real-time
docker-compose logs -f

# View last 100 lines
docker-compose logs --tail=100

# Filter by time
docker-compose logs --since=30m

# View specific service logs
docker-compose logs -f mb-album-tracker
```

### Container Management

```bash
# Check status
docker-compose ps

# Restart application
docker-compose restart

# Stop application
docker-compose down

# Start application
docker-compose up -d

# Full restart (rebuild)
docker-compose down
docker-compose build
docker-compose up -d
```

### Health Checks

The application includes automatic health checks:

```bash
# Manual health check
curl http://localhost:8000/health

# Response (healthy):
{
  "status": "healthy",
  "data_directory": "/data",
  "data_accessible": true
}
```

Docker automatically restarts unhealthy containers.

### System Resources

Monitor system resources:

```bash
# Overall system
htop

# Docker containers
docker stats

# Disk space
df -h
docker system df

# Clean up unused Docker resources
docker system prune -a
```

### Updates

Update to latest version:

```bash
# Pull latest code
git pull

# Rebuild and restart
./deploy.sh update
```

The `update` command:
- Pulls latest code (if git repo)
- Updates version info
- Rebuilds Docker image
- Restarts application
- Preserves data

### Scheduled Backups

Setup automatic daily backups with cron:

```bash
# Edit crontab
crontab -e

# Add daily backup at 2 AM
0 2 * * * cd /path/to/mb_album && ./deploy.sh backup && mv album-data.tgz backups/album-data-$(date +\%Y\%m\%d).tgz

# Keep only last 7 days
0 3 * * * find /path/to/mb_album/backups -name "album-data-*.tgz" -mtime +7 -delete
```

---

## Troubleshooting

### Build Failures

**Problem: Build fails with "no space left on device"**
```bash
# Check disk space
df -h

# Clean up Docker resources
docker system prune -a

# If still failing, clean up system
sudo apt clean
sudo apt autoremove
```

**Problem: Build extremely slow on Raspberry Pi**
- Normal! Pi builds take 15-20 minutes
- Ensure adequate cooling
- Monitor with `htop` - CPU should be at 100%
- Consider building overnight

**Problem: npm/node errors during build**
```bash
# Clear npm cache and rebuild
docker-compose build --no-cache
```

### Runtime Errors

**Problem: Container exits immediately**
```bash
# Check logs
docker-compose logs

# Common causes:
# 1. Missing .env file
cp .env.example .env
# Edit .env with credentials

# 2. Invalid Spotify credentials
# Verify credentials at https://developer.spotify.com

# 3. Port already in use
# Change port in docker-compose.yml
```

**Problem: "Permission denied" errors in logs**
```bash
# Fix volume permissions
docker-compose down
docker run --rm -v mb_album_album_data:/data alpine chown -R 999:999 /data
docker-compose up -d
```

**Problem: Cannot connect to Spotify**
```bash
# Check redirect URI matches exactly
# In Spotify Developer Console: http://YOUR-IP:8000/spotify/callback
# In .env: SPOTIFY_REDIRECT_URI=http://YOUR-IP:8000/spotify/callback

# Restart after changing .env
docker-compose restart
```

### Data Issues

**Problem: No albums showing after restore**
```bash
# Verify data was restored
docker-compose exec mb-album-tracker ls -la /data

# Should see:
# catalog.csv (with size > 0)
# barcode_tracks.json
# barcode_queue.db
# coverart/ (directory with jpg files)

# If files missing, re-run restore
docker-compose down
./deploy.sh restore-data
docker-compose up -d
```

**Problem: Cover art not displaying**
```bash
# Check coverart directory
docker-compose exec mb-album-tracker ls /data/coverart | wc -l

# If empty, check archive contents
tar tzf album-data.tgz | grep coverart | head

# Verify restore included coverart
./deploy.sh restore-data
```

### Network Issues

**Problem: Cannot access application from network**
```bash
# Check container is running
docker-compose ps

# Check port binding
docker-compose ps
# Should show: 0.0.0.0:8000->8000/tcp

# Check firewall
sudo ufw status
sudo ufw allow 8000/tcp

# Check if port is listening
sudo netstat -tlnp | grep 8000
```

**Problem: Spotify callback fails**
```bash
# Verify redirect URI
echo $SPOTIFY_REDIRECT_URI

# Must match EXACTLY in Spotify Developer Console
# Including protocol (http/https), domain, and port
```

### Architecture Issues

**Problem: "exec format error" when starting container**

This means you're trying to run a container built for a different architecture.

```bash
# Solution: Build locally instead of pulling image
# Ensure docker-compose.override.yml exists
ls docker-compose.override.yml

# If missing, deploy script will create it
./deploy.sh deploy

# Or create manually:
cp docker-compose.override.yml.example docker-compose.override.yml
docker-compose build
docker-compose up -d
```

### Memory Issues (Raspberry Pi)

**Problem: Build fails with memory errors**
```bash
# Check memory
free -h

# If less than 500MB free:
# 1. Stop other services temporarily
sudo systemctl stop [service-name]

# 2. Increase swap (if needed)
sudo dphys-swapfile swapoff
sudo nano /etc/dphys-swapfile
# Set: CONF_SWAPSIZE=2048
sudo dphys-swapfile setup
sudo dphys-swapfile swapon

# 3. Try build again
docker-compose build
```

**Problem: Application restarts frequently**
```bash
# Check memory usage
docker stats

# Reduce workers in .env
WORKERS=2  # or even 1 for 1GB Pi

# Restart
docker-compose restart
```

---

## Architecture Notes

### Multi-Architecture Support

The Dockerfile uses multi-stage builds and works on:
- x86_64 (Intel/AMD servers)
- ARM64 (Raspberry Pi 4/5, ARM servers)
- ARM32 (older Raspberry Pi models)

Docker automatically builds for the host architecture when you use `docker-compose build`.

### Why Local Builds?

The default `docker-compose.yml` uses pre-built images from Docker Hub:
```yaml
image: vanceb/mb-album:latest
```

However, pre-built images are typically x86_64 only. For Raspberry Pi or other architectures, you need to build locally.

The `deploy.sh` script handles this automatically by creating `docker-compose.override.yml` which tells Docker to build locally instead of pulling.

### Manual Architecture Override

If you need to manually control this:

**Use pre-built image (x86_64 only):**
```bash
# Remove override
rm docker-compose.override.yml

# Pull and start
docker-compose pull
docker-compose up -d
```

**Build locally (any architecture):**
```bash
# Create override
cp docker-compose.override.yml.example docker-compose.override.yml

# Build and start
docker-compose build
docker-compose up -d
```

### Cross-Architecture Builds (Advanced)

To build for a different architecture on your dev machine:

```bash
# Setup buildx (one time)
docker buildx create --name multiarch --use

# Build for ARM64 (Raspberry Pi 4)
docker buildx build --platform linux/arm64 -t mb-album:arm64 .

# Build for ARM32 (Raspberry Pi 3)
docker buildx build --platform linux/arm/v7 -t mb-album:armv7 .

# Build for multiple platforms
docker buildx build --platform linux/amd64,linux/arm64,linux/arm/v7 -t mb-album:multi .
```

---

## Production Best Practices

### Security

1. **Use reverse proxy** (Caddy, Nginx) for HTTPS
2. **Firewall configuration:**
```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow ssh
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw enable
```

3. **Keep system updated:**
```bash
sudo apt update && sudo apt upgrade -y
```

4. **Secure .env file:**
```bash
chmod 600 .env
```

### Reverse Proxy Setup

**Caddy (automatic HTTPS):**
```caddyfile
albums.yourdomain.com {
    reverse_proxy localhost:8000
}
```

**Nginx:**
```nginx
server {
    listen 80;
    server_name albums.yourdomain.com;

    location / {
        proxy_pass http://localhost:8000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

### Monitoring

Consider adding:
- Uptime monitoring (UptimeRobot, Healthchecks.io)
- Log aggregation (Logstash, Papertrail)
- Metrics (Prometheus, Grafana)

### Backup Strategy

1. **Daily automated backups** (see Scheduled Backups section)
2. **Off-site backup storage** (cloud, separate server)
3. **Test restores regularly** (quarterly)
4. **Keep 7 daily, 4 weekly, 12 monthly backups**

---

## Getting Help

### Debug Information

When asking for help, provide:

```bash
# System info
uname -a
docker --version
docker-compose --version

# Container status
docker-compose ps

# Recent logs
docker-compose logs --tail=50

# Resource usage
docker stats --no-stream
df -h
free -h
```

### Common Resources

- [Project Repository](https://github.com/yourusername/mb_album)
- [Docker Documentation](https://docs.docker.com/)
- [MusicBrainz API](https://musicbrainz.org/doc/MusicBrainz_API)
- [Spotify Developer Console](https://developer.spotify.com/dashboard)

---

## Appendix: Command Reference

### deploy.sh Commands

```bash
./deploy.sh backup        # Create album-data.tgz backup
./deploy.sh init-remote   # Setup remote system (first time)
./deploy.sh deploy        # Full deployment (build + data + start)
./deploy.sh update        # Update existing deployment
./deploy.sh restore-data  # Restore data from archive
```

### Docker Compose Commands

```bash
docker-compose up -d           # Start in background
docker-compose down            # Stop and remove containers
docker-compose restart         # Restart services
docker-compose ps              # Show status
docker-compose logs -f         # Follow logs
docker-compose build           # Build/rebuild images
docker-compose exec <service> bash  # Shell into container
```

### Docker Volume Commands

```bash
docker volume ls                        # List volumes
docker volume inspect <volume>          # Show volume details
docker volume rm <volume>               # Delete volume
docker run --rm -v <volume>:/data alpine ls /data  # List volume contents
```

### Useful One-liners

```bash
# Quick health check
curl -s http://localhost:8000/health | jq

# Watch logs for errors
docker-compose logs -f | grep -i error

# Check catalog size
docker-compose exec mb-album-tracker wc -l /data/catalog.csv

# Count cover art files
docker-compose exec mb-album-tracker find /data/coverart -name "*.jpg" | wc -l

# Disk usage by service
docker system df

# Clean everything and start fresh (⚠️  DELETES DATA)
docker-compose down -v
docker system prune -a
./deploy.sh deploy
```
