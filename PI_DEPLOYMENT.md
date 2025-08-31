# Raspberry Pi Deployment Guide

This guide covers deploying the MB Album Tracker on a Raspberry Pi using Docker.

## Quick Start

### 1. Install Dependencies on Raspberry Pi

```bash
# Download and run the setup script
curl -fsSL https://raw.githubusercontent.com/your-username/mb_album/docker-deployment/pi-setup.sh -o pi-setup.sh
chmod +x pi-setup.sh
./pi-setup.sh
```

**OR** manually install dependencies:
```bash
# Install Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER

# Install Docker Compose
COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | grep -Po '"tag_name": "\K.*?(?=")')
sudo curl -L "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
sudo chmod +x /usr/local/bin/docker-compose

# Log out and back in, or run: newgrp docker
```

### 2. Clone Repository

```bash
git clone https://github.com/your-username/mb_album.git
cd mb_album
git checkout docker-deployment
```

### 3. Deploy Application

```bash
# One-command deployment
./deploy.sh
```

This will:
- Configure docker-compose.yml for local building
- Create .env file from template
- Build the Docker image (10-20 minutes on Pi)
- Start the application

### 4. Configure Spotify Credentials

Edit the `.env` file with your Spotify API credentials:
```bash
nano .env
```

Required settings:
```
SPOTIFY_CLIENT_SECRET=your_spotify_client_secret_here
SPOTIFY_REDIRECT_URI=http://your-pi-ip:8000/spotify/callback
```

Then restart:
```bash
docker-compose restart
```

## Data Migration

If migrating from an existing installation:

### 1. Backup Data on Old System

```bash
# Create backup directory
mkdir data_backup

# Copy data files
cp catalog.csv data_backup/
cp starred*.csv data_backup/
cp *.json data_backup/
cp *.db data_backup/
cp -r coverart data_backup/
```

### 2. Transfer to Raspberry Pi

Transfer the `data_backup/` directory to your Pi, then:

```bash
# Run migration script
./migrate-data.sh
```

## Manual Commands

### Build and Start
```bash
# Configure for local build
sed -i 's/image: vanceb\/mb-album:latest/# image: vanceb\/mb-album:latest/' docker-compose.yml
sed -i 's/#build: \./build: ./' docker-compose.yml

# Build and start
docker-compose build
docker-compose up -d
```

### Check Status
```bash
docker-compose ps
docker-compose logs -f
```

### Data Migration (Manual)
```bash
docker-compose down
docker run --rm \
    -v mb_album_album_data:/data \
    -v "$(pwd)/data_backup":/backup \
    alpine sh -c "cp -r /backup/* /data/ && chown -R 999:999 /data/*"
docker-compose up -d
```

## Troubleshooting

### Build Issues
- **Out of memory**: Ensure at least 1GB free RAM during build
- **Out of disk space**: Ensure at least 2GB free disk space
- **Slow build**: Normal on Pi - can take 15-20 minutes

### Runtime Issues
- **Permission errors**: Run `./migrate-data.sh` to fix file permissions
- **Port conflicts**: Change port in docker-compose.yml if 8000 is taken
- **ARM compatibility**: This method builds natively on Pi, avoiding architecture issues

### Performance Tips
- Use fast SD card (Class 10 or better)
- Ensure adequate cooling during build
- Monitor with `htop` and `df -h`

## Accessing the Application

Once deployed, access at:
- **Local**: http://localhost:8000
- **Network**: http://[PI_IP_ADDRESS]:8000

Find Pi IP with: `hostname -I`