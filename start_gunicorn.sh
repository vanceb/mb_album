#!/bin/bash

# Activate virtual environment
source venv/bin/activate

# Start gunicorn with configuration file
exec gunicorn -c gunicorn.conf.py app:app