# Use Python 3.10 as base
FROM python:3.10-slim

# Set working directory
WORKDIR /app

# Install system dependencies for OpenCV and Nginx
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    wget \
    build-essential \
    nginx \
    libgl1 \
    libglib2.0-0 \
    libsm6 \
    libxext6 \
    libxrender1 \
    libgomp1 \
    libxcb1 \
    && rm -rf /var/lib/apt/lists/*

# Copy requirements first (for better caching)
COPY requirements.txt .

# Install Python dependencies
RUN pip install --no-cache-dir -r requirements.txt
RUN pip install --no-cache-dir timm

# Copy mobile_sam source code
COPY mobile_sam /app/mobile_sam

# Install mobile_sam as editable
RUN pip install --no-cache-dir -e /app/mobile_sam

# Copy main application
COPY main.py .

# Download MobileSAM weights
RUN wget -c https://github.com/ChaoningZhang/MobileSAM/raw/master/weights/mobile_sam.pt -O mobile_sam.pt

# Set environment variables
ENV MAX_IMAGE_SIZE=512

# Create Nginx config (proxy to FastAPI on localhost)
RUN echo 'server { \
    listen 7860; \
    server_name localhost; \
    client_max_body_size 50M; \
    \
    # Serve static frontend files \
    location / { \
        root /usr/share/nginx/html; \
        index index.html; \
        try_files $uri $uri/ /index.html; \
    } \
    \
    # Proxy API requests to FastAPI (running on same container) \
    location /upload { \
        proxy_pass http://127.0.0.1:8000/upload; \
        proxy_http_version 1.1; \
        proxy_set_header Host $host; \
        proxy_set_header X-Real-IP $remote_addr; \
        proxy_read_timeout 300s; \
    } \
    \
    location /segment { \
        proxy_pass http://127.0.0.1:8000/segment; \
        proxy_http_version 1.1; \
        proxy_set_header Host $host; \
    } \
    \
    location /status { \
        proxy_pass http://127.0.0.1:8000/status; \
        proxy_http_version 1.1; \
        proxy_set_header Host $host; \
    } \
    \
    location /download { \
        proxy_pass http://127.0.0.1:8000/download; \
        proxy_http_version 1.1; \
        proxy_set_header Host $host; \
    } \
    \
    location /cleanup { \
        proxy_pass http://127.0.0.1:8000/cleanup; \
        proxy_http_version 1.1; \
        proxy_set_header Host $host; \
    } \
    \
    location /health { \
        proxy_pass http://127.0.0.1:8000/health; \
        proxy_http_version 1.1; \
        proxy_set_header Host $host; \
    } \
}' > /etc/nginx/sites-available/default

# Copy frontend files
COPY index.html /usr/share/nginx/html/index.html
COPY style.css /usr/share/nginx/html/style.css 2>/dev/null || echo "/* styles */" > /usr/share/nginx/html/style.css

# Create startup script
RUN echo '#!/bin/bash\n\
# Start FastAPI backend on port 8000 in background\n\
cd /app\n\
python -m uvicorn main:app --host 127.0.0.1 --port 8000 &\n\
# Start Nginx on port 7860\n\
nginx -g "daemon off;"' > /start.sh && chmod +x /start.sh

# Expose port 7860 (Hugging Face requirement)
EXPOSE 7860

# Run startup script
CMD ["/start.sh"]