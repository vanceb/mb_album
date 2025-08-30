# Gunicorn configuration file for MusicBrainz Album Tracker
import os

# Server socket - configurable for containerized environments
port = os.getenv('PORT', '8000')
bind = f"0.0.0.0:{port}"
backlog = 2048

# Worker processes - configurable based on container resources
workers = int(os.getenv('WORKERS', '4'))
worker_class = "sync"
worker_connections = 1000
max_requests = int(os.getenv('MAX_REQUESTS', '1000'))
max_requests_jitter = int(os.getenv('MAX_REQUESTS_JITTER', '100'))
preload_app = False
timeout = int(os.getenv('TIMEOUT', '120'))
keepalive = 2

# Logging - configurable log level for production/debug
accesslog = "-"
errorlog = "-"
loglevel = os.getenv('LOG_LEVEL', 'info')
access_log_format = '%(h)s %(l)s %(u)s %(t)s "%(r)s" %(s)s %(b)s "%(f)s" "%(a)s" %(D)s'

# Process naming
proc_name = "mb-album-tracker"

# Server mechanics
daemon = False
pidfile = "/tmp/gunicorn.pid"
user = None
group = None
tmp_upload_dir = None

# SSL (uncomment and configure if using HTTPS)
# keyfile = "/path/to/keyfile"
# certfile = "/path/to/certfile"