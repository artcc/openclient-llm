# Running LiteLLM with Docker

This example runs [LiteLLM](https://docs.litellm.ai) and PostgreSQL with Docker Compose. It routes chat requests to
an existing Ollama server and includes optional examples for OpenAI, DeepSeek and web search.

Create a directory for `docker-compose.yml`, `.env` and `config.yaml`. Run the commands below from that directory.
The example publishes the gateway on `127.0.0.1:4000`. For remote clients, use a private network or an HTTPS reverse
proxy and restrict access to the admin dashboard.

## Reference

- [Docker quickstart](https://docs.litellm.ai/docs/proxy/docker_quick_start)
- [Proxy configuration](https://docs.litellm.ai/docs/proxy/configs)
- [Virtual keys](https://docs.litellm.ai/docs/proxy/virtual_keys)

## docker-compose.yml

```yaml
services:
  litellm-db:
    image: postgres:16-alpine
    container_name: litellm-db
    restart: unless-stopped
    environment:
      POSTGRES_USER: litellm
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:?Set POSTGRES_PASSWORD in .env}
      POSTGRES_DB: litellm
    volumes:
      - ./pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U litellm -d litellm"]
      interval: 10s
      timeout: 5s
      retries: 5

  litellm:
    image: docker.litellm.ai/berriai/litellm:latest
    container_name: litellm
    restart: unless-stopped
    depends_on:
      litellm-db:
        condition: service_healthy
    volumes:
      - ./config.yaml:/app/config.yaml:ro
    ports:
      - "127.0.0.1:4000:4000"
    environment:
      LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY:?Set LITELLM_MASTER_KEY in .env}
      LITELLM_SALT_KEY: ${LITELLM_SALT_KEY:?Set LITELLM_SALT_KEY in .env}
      DATABASE_URL: postgresql://litellm:${POSTGRES_PASSWORD}@litellm-db:5432/litellm
      OPENAI_API_KEY: ${OPENAI_API_KEY:-}
      DEEPSEEK_API_KEY: ${DEEPSEEK_API_KEY:-}
      FIRECRAWL_API_KEY: ${FIRECRAWL_API_KEY:-}
      BRAVE_API_KEY: ${BRAVE_API_KEY:-}
      LINKUP_API_KEY: ${LINKUP_API_KEY:-}
    command: ["--config", "/app/config.yaml", "--port", "4000"]
    extra_hosts:
      - "host.docker.internal:host-gateway"
```

## Reference .env

For a **new installation**, generate three different values with `openssl rand -hex 32`. Use the hex password
directly in the database URL above. Keep `.env` private and outside version control. Back up `LITELLM_SALT_KEY`
with your secrets: changing it makes stored provider credentials unreadable.

```env
LITELLM_MASTER_KEY=sk-REPLACE_WITH_FIRST_HEX_VALUE
LITELLM_SALT_KEY=sk-REPLACE_WITH_SECOND_HEX_VALUE
POSTGRES_PASSWORD=REPLACE_WITH_THIRD_HEX_VALUE

# Fill in only the providers you use.
OPENAI_API_KEY=
DEEPSEEK_API_KEY=
FIRECRAWL_API_KEY=
BRAVE_API_KEY=
LINKUP_API_KEY=
```

## Reference config.yaml

Keep only the models you have access to. For a local-only setup, keep the Ollama entry and remove the cloud
entries and the entire `search_tools` section. For cloud-only use, remove the Ollama entry.

Set `api_base` to the [Ollama](https://docs.litellm.ai/docs/providers/ollama) address **as seen from the LiteLLM
container**, without `/v1`. The example assumes an Ollama service named `ollama` on the same Docker network.
For a server running on the Docker host, use `http://host.docker.internal:11434` if it listens on an interface
reachable from the container. `localhost` inside the container points to LiteLLM itself.

```yaml
model_list:
  # Chat — Ollama
  - model_name: gemma4:12b
    litellm_params:
      model: ollama_chat/gemma4:12b
      api_base: http://ollama:11434

  # Chat — DeepSeek
  - model_name: deepseek-v4-flash
    litellm_params:
      model: deepseek/deepseek-v4-flash
      api_key: os.environ/DEEPSEEK_API_KEY

  # Chat — OpenAI
  - model_name: gpt-5.6-sol
    litellm_params:
      model: openai/gpt-5.6-sol
      api_key: os.environ/OPENAI_API_KEY

  # Text to speech
  - model_name: tts-1
    litellm_params:
      model: openai/tts-1
      api_key: os.environ/OPENAI_API_KEY

  # Speech to text
  - model_name: gpt-4o-mini-transcribe
    litellm_params:
      model: openai/gpt-4o-mini-transcribe
      api_key: os.environ/OPENAI_API_KEY

  # Image generation
  - model_name: gpt-image-2
    litellm_params:
      model: openai/gpt-image-2
      api_key: os.environ/OPENAI_API_KEY

search_tools:
  - search_tool_name: brave-search
    litellm_params:
      search_provider: brave
      api_key: os.environ/BRAVE_API_KEY

  - search_tool_name: firecrawl-search
    litellm_params:
      search_provider: firecrawl
      api_key: os.environ/FIRECRAWL_API_KEY

  - search_tool_name: linkup-search
    litellm_params:
      search_provider: linkup
      api_key: os.environ/LINKUP_API_KEY

general_settings:
  master_key: os.environ/LITELLM_MASTER_KEY
  database_url: os.environ/DATABASE_URL

litellm_settings:
  drop_params: true
  modify_params: true
  route_all_chat_openai_to_responses: true
```

## Start the gateway

For a self-contained local example, add this service under `services:` in `docker-compose.yml` if you do not
already run Ollama. Docker Compose makes it reachable at `http://ollama:11434` without publishing another port.

```yaml
  ollama:
    image: ollama/ollama:latest
    restart: unless-stopped
    volumes:
      - ./ollama-data:/root/.ollama
```

Start the services and check readiness. The first startup can take a moment while LiteLLM prepares the database.

```bash
docker compose up -d
docker compose ps
curl -fsS http://127.0.0.1:4000/health/readiness
```

If you added the Ollama service above, download the model before sending the first request:

```bash
docker compose exec ollama ollama pull gemma4:12b
```

## Create a virtual key and test chat

Open [the admin dashboard](http://127.0.0.1:4000/ui). For this setup, sign in as `admin` with `LITELLM_MASTER_KEY`.
Go to **Virtual Keys → Create New Key** and grant access to the models you need. Keep the master key for
administration. Give each client its own virtual key.

In Bash, enter the virtual key when prompted. Use the same terminal for the examples below.

```bash
LITELLM_URL=http://127.0.0.1:4000
read -rsp "LiteLLM virtual key: " LITELLM_API_KEY
echo
curl -fsS "$LITELLM_URL/models" -H "Authorization: Bearer $LITELLM_API_KEY"
```

Use a chat model ID from the list. If you choose a cloud model, the request may incur provider charges.

```bash
curl -fsS "$LITELLM_URL/chat/completions" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $LITELLM_API_KEY" \
  -d '{
    "model": "gemma4:12b",
    "messages": [{"role": "user", "content": "Hello"}]
  }'
```

## Skills Hub

The optional [Skills Hub API](https://docs.litellm.ai/docs/skills_gateway/api) requires LiteLLM **1.110.0 or later**
and up-to-date database migrations. Use the gateway root for these routes.

If chat works but the catalog returns `403`, check the virtual key's **Allowed Routes**. For example, a key
restricted to `llm_api_routes` may also need `/skill-hub/skills` to list the catalog. Check the individual routes
for the operations you need:

| Request | Purpose |
|---|---|
| `GET /skill-hub/skills` | List visible skills |
| `GET /skill-hub/skills/{name}` | Read metadata |
| `GET /skill-hub/skills/{name}/content` | Preview `SKILL.md` |
| `GET /skill-hub/skills/{name}/archive` | Download the portable ZIP |

Test with the client's virtual key:

```bash
curl -fsS "$LITELLM_URL/skill-hub/skills?offset=0&limit=100" \
  -H "Authorization: Bearer $LITELLM_API_KEY"
```

If the catalog loads but a private skill is missing, check [Allowed Skills](https://docs.litellm.ai/docs/skills_gateway/access)
on the key and its team. When both specify a list, the skill must appear on both.

## Operational notes

- Check startup errors with `docker compose logs --tail=100 litellm`.
- After changing `config.yaml`, restart the proxy with `docker compose restart litellm`. After editing `.env`, run `docker compose up -d` to apply the new environment.
- PostgreSQL stores its data in `./pgdata`. Keep the original data path and credentials when adapting an existing installation.
- The example follows the Docker quickstart's `latest` tag. Pin a tested release or digest and back up the database before upgrading a persistent deployment.
