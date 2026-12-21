# Running Ollama with Docker

This example runs [Ollama](https://ollama.com) with Docker Compose, downloads a model and sends a first chat
request. Start with the CPU configuration or add NVIDIA GPU support before starting the container.

Save `docker-compose.yml` and `.env` in the same directory and run the commands below from there.
Ollama's [local API](https://docs.ollama.com/api/authentication) requires no authentication, so the example
publishes port `11434` only on the Docker host's loopback interface. For remote access, use a VPN or an
authenticated HTTPS reverse proxy. Keep the raw API off the public internet.

## Reference

- [Docker setup](https://docs.ollama.com/docker)
- [Model library](https://ollama.com/library)
- [OpenAI compatibility](https://docs.ollama.com/openai)

## docker-compose.yml

```yaml
services:
  ollama:
    image: ollama/ollama:latest
    ports:
      - "127.0.0.1:11434:11434"
    volumes:
      - ${OLLAMA_DATA:-./ollama-data}:/root/.ollama
    environment:
      OLLAMA_HOST: "0.0.0.0:11434"
      OLLAMA_KEEP_ALIVE: ${OLLAMA_KEEP_ALIVE:-5m}
      OLLAMA_MAX_LOADED_MODELS: ${OLLAMA_MAX_LOADED_MODELS:-1}
      OLLAMA_NUM_PARALLEL: ${OLLAMA_NUM_PARALLEL:-1}
      OLLAMA_MAX_QUEUE: ${OLLAMA_MAX_QUEUE:-32}
    restart: unless-stopped
```

### Optional NVIDIA GPU support

Install the NVIDIA driver and configure the [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
for Docker on the host. Add the following block under `services.ollama`, at the same indentation as `ports`:

```yaml
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: all
              capabilities: [gpu]
```

Docker Desktop on macOS does not provide GPU passthrough for this container. For Apple silicon GPU acceleration,
use [Ollama for macOS](https://ollama.com/download/mac).

## Reference .env

These optional values keep one model loaded for five minutes after use and process one request at a time.
If you already have model data, set `OLLAMA_DATA` to the existing directory mounted at `/root/.ollama`.

```env
OLLAMA_DATA=./ollama-data
OLLAMA_KEEP_ALIVE=5m
OLLAMA_MAX_LOADED_MODELS=1
OLLAMA_NUM_PARALLEL=1
OLLAMA_MAX_QUEUE=32
```

## Start Ollama and download a model

Choose a model that fits your available memory. This example uses [Gemma 4](https://ollama.com/library/gemma4:12b).
For a smaller download, replace `gemma4:12b` with `gemma4:e2b` in both the pull command and the chat request.

```bash
docker compose up -d
docker compose exec ollama ollama pull gemma4:12b
docker compose exec ollama ollama list
```

## Test the OpenAI-compatible API

The OpenAI-compatible base URL is `http://127.0.0.1:11434/v1`. Ollama's native API uses `/api` on the same port.

```bash
curl -fsS http://127.0.0.1:11434/v1/models

curl -fsS http://127.0.0.1:11434/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "gemma4:12b",
    "messages": [{"role": "user", "content": "Hello"}],
    "stream": false
  }'
```

The first request can take longer while the model loads. Run `docker compose exec ollama ollama ps` to see
which models are loaded and how much of each is running on the CPU or GPU.

## Useful commands

```bash
docker compose exec ollama ollama run gemma4:12b  # Start an interactive chat
docker compose exec ollama ollama show gemma4:12b # Inspect model capabilities
docker compose logs --tail=100 ollama             # Check startup and inference logs
docker compose down                               # Stop the service and keep downloaded models
```
