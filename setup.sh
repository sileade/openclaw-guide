#!/bin/bash
set -e

# --- Helper Functions ---

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

print_header() {
    echo -e "\n\e[1;34m--- $1 ---\e[0m"
}

print_success() {
    echo -e "\e[32m✅ $1\e[0m"
}

print_error() {
    echo -e "\e[31m❌ $1\e[0m" >&2
    exit 1
}

# --- Main Script ---

print_header "1. Checking Prerequisites"

if ! command_exists docker; then print_error "Docker is not installed."; fi
if ! command_exists docker-compose; then print_error "Docker Compose is not installed."; fi
if ! command_exists jq; then print_error "jq is not installed. Please install it (e.g., sudo apt-get install jq)."; fi
if ! command_exists curl; then print_error "curl is not installed."; fi

print_success "All prerequisites are met."

print_header "2. Loading Configuration"

if [ ! -f .env ]; then
    if [ -f .env.example ]; then
        cp .env.example .env
        print_error ".env file created from .env.example. Please fill it out and run the script again."
    else
        print_error ".env file not found and no .env.example to copy."
    fi
fi

source .env

# Validate required variables
if [ -z "$OLLAMA_BASE_URL" ]; then print_error "OLLAMA_BASE_URL is not set in .env"; fi
if [ -z "$TELEGRAM_BOT_TOKEN" ]; then print_error "TELEGRAM_BOT_TOKEN is not set in .env"; fi

# Generate Gateway Token if not set
if [ -z "$OPENCLAW_GATEWAY_TOKEN" ]; then
    echo "Generating new Gateway Token..."
    OPENCLAW_GATEWAY_TOKEN=$(openssl rand -hex 32)
    sed -i "s/OPENCLAW_GATEWAY_TOKEN=.*/OPENCLAW_GATEWAY_TOKEN=$OPENCLAW_GATEWAY_TOKEN/" .env
    print_success "Gateway Token generated and saved to .env"
fi

print_success "Configuration loaded."

print_header "3. Checking Ollama Connection"

OLLAMA_API_URL="${OLLAMA_BASE_URL%/}/api/tags"
if curl -s --head "$OLLAMA_API_URL" | head -n 1 | grep "200 OK" > /dev/null; then
    print_success "Successfully connected to Ollama at $OLLAMA_BASE_URL"
else
    print_error "Could not connect to Ollama at $OLLAMA_BASE_URL. Please check the URL and ensure Ollama is running."
fi

print_header "4. Generating OpenClaw Config"

mkdir -p config workspace

CONFIG_FILE="./config/openclaw.json"

# Use jq to create the config file from scratch
jq -n \
  --arg gateway_token "$OPENCLAW_GATEWAY_TOKEN" \
  --arg ollama_base_url "${OLLAMA_BASE_URL%/}/v1" \
  --arg ollama_model "${OLLAMA_MODEL:-qwen3-coder}" \
  --arg telegram_token "$TELEGRAM_BOT_TOKEN" \
  --arg telegram_admin "${TELEGRAM_ADMIN_ID:-}" \
  '{
    "gateway": {
      "mode": "local",
      "port": 18789,
      "bind": "0.0.0.0",
      "auth": { "mode": "token", "token": $gateway_token }
    },
    "agents": {
      "defaults": {
        "model": ("ollama/" + $ollama_model),
        "workspace": "/home/node/.openclaw/workspace"
      }
    },
    "models": {
      "providers": {
        "ollama": {
          "type": "openai-compatible",
          "baseURL": $ollama_base_url,
          "apiKey": "ollama"
        }
      }
    },
    "channels": {
      "telegram": {
        "botToken": $telegram_token,
        "adminIds": (if $telegram_admin != "" then [$telegram_admin] else [] end)
      }
    }
  }' > "$CONFIG_FILE"

print_success "openclaw.json generated successfully."

print_header "5. Starting Docker Containers"

echo "Pulling latest Docker image..."
docker-compose pull

echo "Starting OpenClaw Gateway..."
docker-compose up -d

print_header "6. Final Health Check"

echo "Waiting for Gateway to become healthy..."
sleep 5 # Give it a moment to start

for i in {1..10}; do
    HEALTH_STATUS=$(docker-compose exec gateway node dist/index.js health --json 2>/dev/null | jq -r '.status')
    if [ "$HEALTH_STATUS" == "ok" ]; then
        print_success "Gateway is healthy and running!"
        echo -e "\n\e[1m🚀 Your OpenClaw instance is ready!\e[0m"
        echo "Start chatting with your bot on Telegram."
        echo "To view logs: docker-compose logs -f"
        echo "To stop: docker-compose down"
        exit 0
    fi
    echo "Waiting... (attempt $i/10)"
    sleep 5
done

print_error "Gateway did not become healthy in time. Check logs with 'docker-compose logs -f'"
