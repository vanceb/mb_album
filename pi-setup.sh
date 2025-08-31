#!/bin/bash
# MB Album Tracker - Raspberry Pi Setup Script
# This script installs all dependencies needed to build and run the app on Raspberry Pi

set -e

echo "🍓 MB Album Tracker - Raspberry Pi Setup"
echo "========================================"

# Check if running on Raspberry Pi
if ! grep -q "Raspberry Pi" /proc/cpuinfo 2>/dev/null && ! grep -q "BCM" /proc/cpuinfo 2>/dev/null; then
    echo "⚠️  Warning: This doesn't appear to be a Raspberry Pi"
    read -p "Continue anyway? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        exit 1
    fi
fi

# Update system
echo "📦 Updating system packages..."
sudo apt update && sudo apt upgrade -y

# Install Docker and Docker Compose
echo "🐳 Installing Docker..."
if ! command -v docker &> /dev/null; then
    # Official Docker install for Raspberry Pi
    curl -fsSL https://get.docker.com -o get-docker.sh
    sudo sh get-docker.sh
    rm get-docker.sh
    
    # Add current user to docker group
    sudo usermod -aG docker $USER
    echo "✅ Docker installed. You'll need to log out and back in for group changes to take effect"
else
    echo "✅ Docker already installed"
fi

# Install Docker Compose (latest version)
echo "🔧 Installing Docker Compose..."
if ! command -v docker-compose &> /dev/null; then
    # Get latest release version
    COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | grep -Po '"tag_name": "\K.*?(?=")')
    
    # Download for ARM architecture
    sudo curl -L "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
    sudo chmod +x /usr/local/bin/docker-compose
    
    # Create symlink for convenience
    sudo ln -sf /usr/local/bin/docker-compose /usr/bin/docker-compose
    echo "✅ Docker Compose installed"
else
    echo "✅ Docker Compose already installed"
fi

# Install Node.js (for frontend building)
echo "📱 Installing Node.js..."
if ! command -v node &> /dev/null; then
    # Install NodeSource repository for latest LTS
    curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash -
    sudo apt-get install -y nodejs
    echo "✅ Node.js installed: $(node --version)"
else
    echo "✅ Node.js already installed: $(node --version)"
fi

# Install Python and pip (should be pre-installed but ensure latest)
echo "🐍 Checking Python installation..."
if ! command -v python3 &> /dev/null; then
    sudo apt install -y python3 python3-pip python3-venv
fi
echo "✅ Python: $(python3 --version)"

# Install Git (for cloning repo)
echo "📝 Installing Git..."
if ! command -v git &> /dev/null; then
    sudo apt install -y git
fi
echo "✅ Git: $(git --version)"

# Install additional build dependencies
echo "🔨 Installing build dependencies..."
sudo apt install -y \
    build-essential \
    curl \
    wget \
    unzip \
    ca-certificates \
    gnupg \
    lsb-release

# Install optional tools for monitoring
echo "📊 Installing monitoring tools..."
sudo apt install -y htop curl

# Create project directory
echo "📁 Setting up project directory..."
PROJECT_DIR="$HOME/mb-album"
if [ ! -d "$PROJECT_DIR" ]; then
    mkdir -p "$PROJECT_DIR"
    echo "✅ Created project directory: $PROJECT_DIR"
else
    echo "✅ Project directory exists: $PROJECT_DIR"
fi

# Create data backup directory
echo "💾 Setting up data directories..."
mkdir -p "$PROJECT_DIR/data_backup"
mkdir -p "$PROJECT_DIR/deployment"

# Check available disk space
echo "💽 Checking disk space..."
AVAILABLE=$(df -h / | awk 'NR==2{print $4}')
echo "Available disk space: $AVAILABLE"

if [ $(df / | awk 'NR==2{print $4}') -lt 2097152 ]; then  # Less than 2GB
    echo "⚠️  Warning: Less than 2GB available. Docker builds may fail."
    echo "Consider cleaning up disk space or using a larger SD card."
fi

# Create deployment helper script
cat > "$PROJECT_DIR/deploy.sh" << 'EOF'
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
fi

# Start building and deployment
echo "🔨 Building application (this may take 10-20 minutes on Pi)..."
docker-compose build

echo "🚀 Starting application..."
docker-compose up -d

echo ""
echo "✅ Deployment complete!"
echo "🌐 Application available at: http://$(hostname -I | awk '{print $1}'):8000"
echo "📋 Check status: docker-compose ps"
echo "📊 View logs: docker-compose logs -f"
EOF

chmod +x "$PROJECT_DIR/deploy.sh"

# Create data migration helper
cat > "$PROJECT_DIR/migrate-data.sh" << 'EOF'
#!/bin/bash
# Data migration helper for MB Album Tracker

set -e

if [ ! -d "data_backup" ] || [ -z "$(ls -A data_backup)" ]; then
    echo "❌ No data found in data_backup/ directory"
    echo "Copy your data files (*.csv, *.json, *.db, coverart/) to data_backup/ first"
    exit 1
fi

echo "📁 Found data files in data_backup/"
echo "🔄 Migrating data to Docker volume..."

# Stop container if running
docker-compose down 2>/dev/null || true

# Copy data to volume
docker run --rm \
    -v mb_album_album_data:/data \
    -v "$(pwd)/data_backup":/backup \
    alpine sh -c "
        echo 'Copying files...'
        cp -r /backup/* /data/ 2>/dev/null || echo 'Some files may not have copied'
        echo 'Setting permissions...'
        chown -R 999:999 /data/* 2>/dev/null || true
        echo 'Migration complete!'
        ls -la /data/
    "

echo "✅ Data migration complete!"
echo "🚀 Start the application with: docker-compose up -d"
EOF

chmod +x "$PROJECT_DIR/migrate-data.sh"

echo ""
echo "🎉 Raspberry Pi setup complete!"
echo "=============================================="
echo ""
echo "📍 Project directory: $PROJECT_DIR"
echo "🔧 Helper scripts created:"
echo "   • $PROJECT_DIR/deploy.sh - Build and deploy the application"
echo "   • $PROJECT_DIR/migrate-data.sh - Migrate data from backup"
echo ""
echo "📋 Next steps:"
echo "1. Clone your repository to $PROJECT_DIR"
echo "2. Copy any existing data files to $PROJECT_DIR/data_backup/"
echo "3. Run: cd $PROJECT_DIR && ./deploy.sh"
echo ""
echo "⚠️  IMPORTANT: If you just installed Docker, log out and back in first!"
echo "   Or run: newgrp docker"
echo ""
echo "💡 Monitor system resources during build:"
echo "   htop  # CPU and memory usage"
echo "   df -h # Disk space"
echo ""