#!/bin/bash
set -e

# Function to check if a command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Check for dependencies
if ! command_exists docker; then
    echo "Error: Docker is not installed. Please install Docker and try again." >&2
    exit 1
fi

if ! command_exists docker-compose; then
    echo "Error: Docker Compose is not installed. Please install Docker Compose and try again." >&2
    exit 1
fi

# Create directories
mkdir -p config workspace

# Check if .env file exists, if not, copy from .env.example
if [ ! -f .env ]; then
    echo "Error: .env file not found. Please create it from the README instructions." >&2
    exit 1
fi

# Source the .env file to get the variables
source .env

# Generate Gateway Token if not set
if [ -z "$OPENCLAW_GATEWAY_TOKEN" ]; then
    echo "Generating new Gateway Token..."
    OPENCLAW_GATEWAY_TOKEN=$(openssl rand -hex 32)
    sed -i "s/OPENCLAW_GATEWAY_TOKEN=.*/OPENCLAW_GATEWAY_TOKEN=$OPENCLAW_GATEWAY_TOKEN/" .env
    echo "Gateway Token saved to .env file."
fi

# Check for required variables
if [ -z "$OLLAMA_BASE_URL" ]; then
    echo "Error: OLLAMA_BASE_URL is not set in the .env file." >&2
    exit 1
fi

if [ -z "$TELEGRAM_BOT_TOKEN" ]; then
    echo "Error: TELEGRAM_BOT_TOKEN is not set in the .env file." >&2
    exit 1
fi

# Pull the latest Docker image
echo "Pulling the latest OpenClaw Docker image..."
docker-compose pull

# Initial configuration with openclaw-cli
echo "Running initial configuration..."
docker-compose run --rm openclaw-cli onboard --no-install-daemon --gateway-bind 0.0.0.0 --gateway-auth token --gateway-token $OPENCLAW_GATEWAY_TOKEN

# Configure Ollama provider
echo "Configuring Ollama provider..."
docker-compose run --rm openclaw-cli providers add --provider-name ollama --provider-type openai-compatible --base-url $OLLAMA_BASE_URL --api-key "ollama"

# Set Ollama as the default provider
echo "Setting Ollama as the default provider..."
docker-compose run --rm openclaw-cli providers default ollama

# Add Telegram channel
echo "Adding Telegram channel..."
docker-compose run --rm openclaw-cli channels add --channel telegram --token $TELEGRAM_BOT_TOKEN

# Start the gateway in detached mode
echo "Starting the OpenClaw Gateway..."
docker-compose up -d openclaw-gateway

echo ""
echo "✅ OpenClaw has been successfully deployed!"
echo "Your Gateway is running and connected to your Telegram bot."
echo "You can now start chatting with your AI assistant in Telegram."
echo ""
echo "To view logs: docker-compose logs -f openclaw-gateway"
echo "To stop: docker-compose down"
