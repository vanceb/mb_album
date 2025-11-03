#!/bin/bash
# MB Album Tracker - Unified Deployment Script
# Handles complete dev → production workflow with architecture-specific builds

set -e

ARCHIVE_NAME="album-data.tgz"
PROJECT_NAME="mb-album"
CONTAINER_NAME="mb-album-tracker"
COMPOSE_OVERRIDE="docker-compose.override.yml"

# Color output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

show_usage() {
    cat << EOF
MB Album Tracker - Deployment Script

Usage: $0 <command>

Commands:
  backup        Create ${ARCHIVE_NAME} from current environment
  init-remote   Setup remote system (install Docker, dependencies)
  deploy        Deploy application (build + restore data + start)
  update        Update existing deployment (pull + rebuild + restart)
  restore-data  Restore ${ARCHIVE_NAME} to running deployment

Typical Workflow:
  Dev system:
    1. ./deploy.sh backup

  Transfer ${ARCHIVE_NAME} to remote system, then:

  Remote system (first time):
    2. ./deploy.sh init-remote
    3. ./deploy.sh deploy

  Remote system (updates):
    4. git pull && ./deploy.sh update

For detailed deployment guide, see: DEPLOYMENT.md
EOF
    exit 1
}

log_info() {
    echo -e "${BLUE}ℹ${NC} $1"
}

log_success() {
    echo -e "${GREEN}✓${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

log_error() {
    echo -e "${RED}✗${NC} $1"
}

check_docker() {
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed"
        log_info "Run: ./deploy.sh init-remote"
        exit 1
    fi
}

check_docker_compose() {
    if ! command -v docker-compose &> /dev/null; then
        log_error "Docker Compose is not installed"
        log_info "Run: ./deploy.sh init-remote"
        exit 1
    fi
}

backup_data() {
    log_info "Creating data backup..."
    echo ""

    # Check if migrate-data.sh exists
    if [ ! -f "migrate-data.sh" ]; then
        log_error "migrate-data.sh not found"
        log_info "This script should be in the same directory"
        exit 1
    fi

    # Run the backup command
    ./migrate-data.sh backup

    # Verify archive was created
    if [ -f "${ARCHIVE_NAME}" ]; then
        ARCHIVE_SIZE=$(du -h "${ARCHIVE_NAME}" | cut -f1)
        echo ""
        log_success "Backup complete!"
        log_info "Archive: ${ARCHIVE_NAME} (${ARCHIVE_SIZE})"
        echo ""
        log_info "Next steps:"
        echo "  1. Transfer ${ARCHIVE_NAME} to your remote system"
        echo "  2. On remote: ./deploy.sh deploy"
    else
        log_error "Backup failed - archive not created"
        exit 1
    fi
}

init_remote() {
    log_info "Initializing remote system..."
    echo ""

    # Check if running as root
    if [ "$EUID" -eq 0 ]; then
        log_warning "Running as root - this is not recommended"
        read -p "Continue anyway? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi

    # Detect system architecture
    ARCH=$(uname -m)
    log_info "Detected architecture: ${ARCH}"

    # Update system
    log_info "Updating system packages..."
    sudo apt update && sudo apt upgrade -y

    # Install Docker
    if command -v docker &> /dev/null; then
        log_success "Docker already installed: $(docker --version)"
    else
        log_info "Installing Docker..."
        curl -fsSL https://get.docker.com -o get-docker.sh
        sudo sh get-docker.sh
        rm get-docker.sh

        # Add current user to docker group
        sudo usermod -aG docker $USER
        log_success "Docker installed"
        log_warning "You need to log out and back in for group changes to take effect"
        log_info "Or run: newgrp docker"
    fi

    # Install Docker Compose
    if command -v docker-compose &> /dev/null; then
        log_success "Docker Compose already installed: $(docker-compose --version)"
    else
        log_info "Installing Docker Compose..."
        COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | grep -Po '"tag_name": "\K.*?(?=")')
        sudo curl -L "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
        sudo chmod +x /usr/local/bin/docker-compose
        sudo ln -sf /usr/local/bin/docker-compose /usr/bin/docker-compose
        log_success "Docker Compose installed: $(docker-compose --version)"
    fi

    # Install additional utilities
    log_info "Installing additional utilities..."
    sudo apt install -y curl wget git htop unzip ca-certificates gnupg lsb-release

    # Check disk space
    log_info "Checking disk space..."
    AVAILABLE=$(df -h / | awk 'NR==2{print $4}')
    AVAILABLE_KB=$(df / | awk 'NR==2{print $4}')
    log_info "Available disk space: ${AVAILABLE}"

    if [ ${AVAILABLE_KB} -lt 2097152 ]; then  # Less than 2GB
        log_warning "Less than 2GB available - Docker builds may fail"
        log_warning "Consider freeing up disk space"
    fi

    echo ""
    log_success "Remote system initialization complete!"
    echo ""
    log_info "Next steps:"
    echo "  1. Clone this repository if you haven't already"
    echo "  2. Transfer ${ARCHIVE_NAME} to this directory"
    echo "  3. Create .env file (see .env.example)"
    echo "  4. Run: ./deploy.sh deploy"
    echo ""
    log_warning "If you just installed Docker, log out and back in first!"
}

deploy_application() {
    log_info "Deploying MB Album Tracker..."
    echo ""

    check_docker
    check_docker_compose

    # Check if we're in the right directory
    if [ ! -f "docker-compose.yml" ]; then
        log_error "docker-compose.yml not found"
        log_info "Are you in the project directory?"
        exit 1
    fi

    # Check for .env file
    if [ ! -f ".env" ]; then
        log_warning ".env file not found"
        if [ -f ".env.example" ]; then
            log_info "Creating .env from template..."
            cp .env.example .env
            log_warning "Please edit .env with your Spotify credentials!"
            echo ""
            read -p "Press Enter after editing .env, or Ctrl+C to exit..."
        else
            log_error ".env.example not found - cannot create .env"
            exit 1
        fi
    fi

    # Setup for local build
    log_info "Configuring for local build..."
    if [ ! -f "${COMPOSE_OVERRIDE}" ]; then
        if [ -f "${COMPOSE_OVERRIDE}.example" ]; then
            cp ${COMPOSE_OVERRIDE}.example ${COMPOSE_OVERRIDE}
            log_success "Created ${COMPOSE_OVERRIDE}"
        else
            log_warning "${COMPOSE_OVERRIDE}.example not found"
            log_info "Creating ${COMPOSE_OVERRIDE} for local build..."
            cat > ${COMPOSE_OVERRIDE} << 'EOF'
version: '3.8'

services:
  mb-album-tracker:
    build: .
    image: mb-album:local
EOF
            log_success "Created ${COMPOSE_OVERRIDE}"
        fi
    else
        log_success "${COMPOSE_OVERRIDE} already exists"
    fi

    # Build the image
    log_info "Building Docker image..."
    log_warning "This may take 10-20 minutes on slower systems..."
    echo ""
    docker-compose build

    log_success "Build complete!"
    echo ""

    # Restore data if archive exists
    if [ -f "${ARCHIVE_NAME}" ]; then
        log_info "Found ${ARCHIVE_NAME} - restoring data..."
        restore_data_impl
    else
        log_warning "No ${ARCHIVE_NAME} found - starting with empty data"
    fi

    # Start the application
    log_info "Starting application..."
    docker-compose up -d

    # Wait a moment for startup
    sleep 3

    # Get the local IP
    LOCAL_IP=$(hostname -I | awk '{print $1}' | tr -d ' ')
    if [ -z "$LOCAL_IP" ]; then
        LOCAL_IP="localhost"
    fi

    echo ""
    log_success "Deployment complete!"
    echo ""
    log_info "Application URLs:"
    echo "  - Local: http://localhost:8000"
    echo "  - Network: http://${LOCAL_IP}:8000"
    echo ""
    log_info "Useful commands:"
    echo "  - Check status: docker-compose ps"
    echo "  - View logs: docker-compose logs -f"
    echo "  - Restart: docker-compose restart"
    echo "  - Stop: docker-compose down"
}

update_deployment() {
    log_info "Updating MB Album Tracker deployment..."
    echo ""

    check_docker
    check_docker_compose

    # Check if deployment exists
    if ! docker-compose ps | grep -q "${CONTAINER_NAME}"; then
        log_error "No existing deployment found"
        log_info "Run: ./deploy.sh deploy"
        exit 1
    fi

    # Pull latest code (optional - user might have already done this)
    if [ -d ".git" ]; then
        log_info "Pulling latest code..."
        git pull
    fi

    # Update version
    if [ -f "update_version.sh" ]; then
        ./update_version.sh
        log_success "Updated version info"
    fi

    # Rebuild image
    log_info "Rebuilding Docker image..."
    docker-compose build --no-cache

    # Restart with new image
    log_info "Restarting application..."
    docker-compose down
    docker-compose up -d

    # Wait for startup
    sleep 3

    log_success "Update complete!"
    echo ""
    log_info "Check status: docker-compose ps"
    log_info "View logs: docker-compose logs -f"
}

restore_data_impl() {
    # Internal function used by both restore-data command and deploy
    if [ ! -f "${ARCHIVE_NAME}" ]; then
        log_error "Archive not found: ${ARCHIVE_NAME}"
        exit 1
    fi

    # Use migrate-data.sh if available
    if [ -f "migrate-data.sh" ]; then
        ./migrate-data.sh restore
    else
        # Fallback: manual restore
        log_warning "migrate-data.sh not found, using manual restore..."

        # Stop container
        docker-compose down 2>/dev/null || true

        # Extract to temp directory
        TEMP_DIR=$(mktemp -d)
        log_info "Extracting archive..."
        tar xzf "${ARCHIVE_NAME}" -C "${TEMP_DIR}"

        # Determine the correct volume name
        VOLUME_NAME=$(docker inspect mb-album-tracker 2>/dev/null | grep -o '"Name": "[^"]*album_data"' | head -1 | cut -d'"' -f4)
        if [ -z "$VOLUME_NAME" ]; then
            # Try common volume names
            if docker volume ls | grep -q "mb_album_album_data"; then
                VOLUME_NAME="mb_album_album_data"
            elif docker volume ls | grep -q "mb-album_album_data"; then
                VOLUME_NAME="mb-album_album_data"
            else
                VOLUME_NAME="mb_album_album_data"
                log_warning "No existing volume found, will create: $VOLUME_NAME"
            fi
        fi

        # Copy to volume
        log_info "Copying data to Docker volume: $VOLUME_NAME"
        docker run --rm \
            -v ${VOLUME_NAME}:/data \
            -v "${TEMP_DIR}":/backup \
            alpine sh -c "
                cp -r /backup/* /data/ 2>/dev/null || echo 'Some files may not have copied'
                chown -R 999:999 /data/* 2>/dev/null || true
            "

        # Cleanup
        rm -rf "${TEMP_DIR}"

        log_success "Data restored!"
    fi
}

restore_data() {
    log_info "Restoring data from ${ARCHIVE_NAME}..."
    echo ""

    check_docker
    check_docker_compose

    restore_data_impl

    # Restart if container was running
    if docker-compose ps | grep -q "${CONTAINER_NAME}"; then
        log_info "Restarting application..."
        docker-compose restart
    fi

    log_success "Data restore complete!"
}

# Main script
case "${1:-}" in
    backup)
        backup_data
        ;;
    init-remote)
        init_remote
        ;;
    deploy)
        deploy_application
        ;;
    update)
        update_deployment
        ;;
    restore-data)
        restore_data
        ;;
    *)
        show_usage
        ;;
esac
