# Multi-stage Docker build for Flask/React Album Tracker
# Stage 1: Build React frontend
FROM node:18-alpine AS frontend-builder

WORKDIR /app

# Copy package files
COPY package.json package-lock.json ./

# Install dependencies (including devDependencies for build)
RUN npm ci

# Copy source code
COPY src/ ./src/
COPY vite.config.js ./
COPY index.html ./

# Build the React application
RUN npm run build

# Stage 2: Python runtime with Flask backend
FROM python:3.11-slim AS runtime

# Set environment variables
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
ENV DATA_PATH=/data
ENV PORT=8000

# Create app user for security
RUN groupadd -r appuser && useradd -r -g appuser appuser

# Install system dependencies
RUN apt-get update && apt-get install -y \
    --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

# Create directories
WORKDIR /app
RUN mkdir -p /data && chown appuser:appuser /data

# Copy Python requirements and install dependencies
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy Python application files
COPY *.py ./
COPY gunicorn.conf.py ./
COPY templates/ ./templates/

# Copy built React files from frontend-builder stage
COPY --from=frontend-builder /app/static/dist/ ./static/dist/

# Copy version file if it exists
COPY version.py ./

# Create static directory and set permissions
RUN mkdir -p ./static/coverart && \
    chown -R appuser:appuser /app && \
    chown -R appuser:appuser /data

# Switch to non-root user
USER appuser

# Create data subdirectories
RUN mkdir -p /data/coverart /data/starred_backups /data/shared_data

# Expose the port
EXPOSE 8000

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD curl -f http://localhost:8000/health || exit 1

# Start the application
CMD ["gunicorn", "-c", "gunicorn.conf.py", "app:app"]