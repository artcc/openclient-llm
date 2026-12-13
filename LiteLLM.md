# Running LiteLLM with Docker

This guide shows how to self-host [LiteLLM](https://docs.litellm.ai) as an OpenAI-compatible proxy using Docker Compose so you can use it as a backend with OpenClient. It covers the full stack: Postgres for persistence, a reference `config.yaml` with both local (Ollama) and cloud models, and common operational commands.

Configure OpenClient with the proxy root, for example `http://your-server:4000`, not
`http://your-server:4000/v1`. OpenClient appends endpoint paths verbatim: core requests use `/models`,
`/model/info`, and `/chat/completions`; audio and search requests use their explicit `/v1/...` paths.

## Reference

- https://docs.litellm.ai/docs/proxy/deploy
- https://docs.litellm.ai/docs/proxy/configs
- https://github.com/BerriAI/litellm

## docker-compose.yml

```yaml
services:
  litellm-db:
    image: postgres:16-alpine
    container_name: litellm-db
    restart: unless-stopped
    environment:
      POSTGRES_USER: litellm
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: litellm
    volumes:
      - /opt/docker/litellm/pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U litellm -d litellm"]
      interval: 10s
      timeout: 5s
      retries: 5

  litellm:
    image: docker.litellm.ai/berriai/litellm-database:main-stable
    container_name: litellm
    restart: unless-stopped
    depends_on:
      litellm-db:
        condition: service_healthy
    volumes:
      - /opt/docker/litellm/config.yaml:/app/config.yaml
    ports:
      - "4000:4000"
    environment:
      LITELLM_MASTER_KEY: ${LITELLM_MASTER_KEY}
      DATABASE_URL: ${DATABASE_URL}
      OPENAI_API_KEY: ${OPENAI_API_KEY}
      ANTHROPIC_API_KEY: ${ANTHROPIC_API_KEY}
      GOOGLE_API_KEY: ${GOOGLE_API_KEY}
      DEEPSEEK_API_KEY: ${DEEPSEEK_API_KEY}
      FIRECRAWL_API_KEY: ${FIRECRAWL_API_KEY}
      BRAVE_API_KEY: ${BRAVE_API_KEY}
    command: ["--config", "/app/config.yaml", "--port", "4000"]
    extra_hosts:
      - "host.docker.internal:host-gateway"
```

## Reference .env

```env
LITELLM_MASTER_KEY=sk-your-master-key
POSTGRES_PASSWORD=your-postgres-password
DATABASE_URL=postgresql://litellm:your-postgres-password@litellm-db:5432/litellm
OPENAI_API_KEY=your-openai-api-key
ANTHROPIC_API_KEY=your-anthropic-api-key
GOOGLE_API_KEY=your-google-api-key
DEEPSEEK_API_KEY=your-deepseek-api-key
FIRECRAWL_API_KEY=your-firecrawl-api-key
BRAVE_API_KEY=your-brave-api-key
```

## Reference config.yaml

Create at `/opt/docker/litellm/config.yaml`:

```yaml
model_list:
  # Ollama — Google
  - model_name: gemma4:12b
    litellm_params:
      model: ollama_chat/gemma4:12b
      api_base: http://your_ollama_ip_server:11434

  # DeepSeek
  - model_name: deepseek-v4-flash
    litellm_params:
      model: deepseek/deepseek-v4-flash
      api_key: os.environ/DEEPSEEK_API_KEY

  - model_name: deepseek-v4-pro
    litellm_params:
      model: deepseek/deepseek-v4-pro
      api_key: os.environ/DEEPSEEK_API_KEY

  # OpenAI
  - model_name: gpt-5.6-sol
    litellm_params:
      model: openai/gpt-5.6-sol
      api_key: os.environ/OPENAI_API_KEY

  - model_name: gpt-5.6-terra
    litellm_params:
      model: openai/gpt-5.6-terra
      api_key: os.environ/OPENAI_API_KEY

  - model_name: gpt-5.6-luna
    litellm_params:
      model: openai/gpt-5.6-luna
      api_key: os.environ/OPENAI_API_KEY

  - model_name: tts-1
    litellm_params:
      model: openai/tts-1
      api_key: os.environ/OPENAI_API_KEY

  - model_name: gpt-4o-mini-transcribe
    litellm_params:
      model: openai/gpt-4o-mini-transcribe
      api_key: os.environ/OPENAI_API_KEY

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

## Operational notes

Prepare the data directory:

```bash
sudo mkdir -p /opt/docker/litellm
sudo chown -R 1000:1000 /opt/docker/litellm
```

Create the configuration file:

```bash
sudo nano /opt/docker/litellm/config.yaml
```

Start the service:

```bash
docker compose up -d
```

Verify the proxy is running:

```bash
curl http://localhost:4000/health/readiness
```

List available models:

```bash
curl http://localhost:4000/models \
  -H "Authorization: Bearer sk-your-master-key"
```

Test a chat completion against a local model:

```bash
curl http://localhost:4000/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer sk-your-master-key" \
  -d '{
    "model": "qwen3:14b",
    "messages": [{"role": "user", "content": "Hello"}]
  }'
```

Internal DNS (e.g. Pi-hole):

- `litellm.yourdomain.com` → `192.168.x.x`

## Skills

Skills are folders containing a `SKILL.md` that LiteLLM stores in its database and injects into chats. The
LiteLLM-hosted registry requires a database-backed server, which the reference stack above already provides
(`DATABASE_URL` + the `litellm-db` service). Skill IDs are prefixed `litellm_skill_`.

OpenClient manages skills from Settings → Skills: load the registry, upload a skill as a `.zip` (the archive must
contain a single top-level folder with `SKILL.md` at its root), enable or disable individual skills, and delete them.
Enabled skills ride along on every chat completion as a `container` payload:

```bash
curl http://localhost:4000/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer sk-your-master-key" \
  -d '{
    "model": "gpt-5.6-sol",
    "messages": [{"role": "user", "content": "Summarize the attached PDF"}],
    "container": {"skills": [{"skill_id": "litellm_skill_abc123"}]}
  }'
```

LiteLLM converts each enabled skill into a tool, injects its `SKILL.md` into the system prompt, and executes any
sandboxed code server-side. Files the sandbox produces come back as `_litellm_generated_files` on the completion and
are attached to the message in OpenClient like generated images.

Direct API access (what OpenClient calls under the hood):

```bash
# List skills
curl "http://localhost:4000/v1/skills?beta=true&limit=100&custom_llm_provider=litellm_proxy" \
  -H "Authorization: Bearer sk-your-master-key"

# Upload a skill (zip with one top-level folder containing SKILL.md)
curl -X POST "http://localhost:4000/v1/skills?beta=true" \
  -H "Authorization: Bearer sk-your-master-key" \
  -F "display_title=PDF Summarizer" \
  -F "custom_llm_provider=litellm_proxy" \
  -F "files[]=@pdf-summarizer.zip"

# Delete a skill
curl -X DELETE "http://localhost:4000/v1/skills/litellm_skill_abc123?beta=true" \
  -H "Authorization: Bearer sk-your-master-key"
```

Optional server settings:

- `litellm_settings.skill_search_embedding_model` enables semantic ranking of the registry via
  `GET /v1/skills?custom_llm_provider=litellm_proxy&query=...&top_k=...`.
- `litellm.public_skills_index: true` additionally exposes the unauthenticated discovery endpoints
  (`/.well-known/agent-skills/index.json`, `/.well-known/skills/index.json`) and per-skill archive downloads.
- Sandboxed code execution (the `litellm_code_execution` tool LiteLLM adds when skills are present) runs through a
  Docker, Podman, or Kubernetes backend on the LiteLLM host.

## Notes

- `LITELLM_MASTER_KEY` must start with `sk-`. Generate one with:

```bash
echo "sk-$(openssl rand -hex 32)"
```

  It is used in the `Authorization` header for every API call:

```bash
Authorization: Bearer sk-xxxxxxxx...
```

Any client (app, n8n, curl, etc.) must include it to use LiteLLM.

- `host.docker.internal` resolves to the host IP via `extra_hosts`, required for LiteLLM to reach Ollama running on the host.
- The `litellm-database` image includes Postgres support for virtual keys and cost tracking. Use `litellm:main-stable` if you don't need a database.
- The admin dashboard is available at `https://litellm.yourdomain.com/ui`.
- OpenClient's basic model listing and chat work without `/model/info`; model metadata and capabilities are then best-effort.
- Image output is supported when a configured model/provider returns image data in chat-completion stream chunks.
  OpenClient does not call LiteLLM's dedicated image-generation endpoint.