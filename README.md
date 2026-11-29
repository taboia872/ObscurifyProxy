# Obscurify Proxy

Proxy **OpenAI-compatible** para o endpoint *convidado* do [Obscurify.ai](https://obscurify.ai)
(`/anon/chat/completions`), rodando **100% local** na sua própria máquina.

**Sem chave. Sem saldo. Sem conta.** O Obscurify banca o modelo convidado
(`deepseek/deepseek-v4-flash`).

---

## Por que isso existe

A API oficial do Obscurify (`/v1`) exige **chave + saldo positivo**. Sem
saldo ela responde `402 insufficient_quota` ("API access needs a positive
balance") — inclusive para os modelos cujo preço é `$0/token`.

O endpoint convidado (`/anon/chat/completions`) não exige nada, mas ele não é
uma API OpenAI:

| | `/v1` (oficial) | `/anon` (convidado) |
|---|---|---|
| Chave | obrigatória | **não precisa** |
| Saldo | obrigatório (`402` sem ele) | **não precisa** |
| `GET /v1/models` | sim (445 modelos) | **não existe** |
| Modelos | todos | **só o DeepSeek V4 Flash** |
| Limite | pela sua cota | ~30 mensagens/hora por IP |

Qualquer cliente OpenAI (AndroidAssist, Hermes, Continue, Aider, um script
Python...) precisa de duas coisas que o `/anon` não dá: uma **lista de
modelos** e um formato de resposta padronizado. É isso que este proxy faz.

---

## Como funciona

```
   AndroidAssist ─┐
   Hermes CLI ────┼──► http://127.0.0.1:8898/v1 ──► obscurify.ai/anon/chat/completions
   seu script ────┘            (este proxy)              (sem chave, sem saldo)
```

1. `GET /v1/models` → devolve um catálogo OpenAI com **1 modelo**
   (`deepseek/deepseek-v4-flash`, 1M de contexto, tools, preço 0).
2. `POST /v1/chat/completions` → o corpo chega no formato OpenAI; o proxy
   troca o `model` pelo único que o convidado aceita, força `stream: true` e
   repassa para o Obscurify.
3. A resposta SSE volta **crua** — tokens e `tool_calls` no formato OpenAI
   original, sem tradução.

### Pensamento (reasoning)

O endpoint convidado só devolve raciocínio quando recebe `reasoning_effort`
(sem ele: zero blocos de raciocínio; com `low`: o bloco `delta.reasoning`
aparece). Mas cada cliente fala o seu dialeto — o llama.cpp usa
`chat_template_kwargs.enable_thinking`, outros não mandam nada. O proxy
traduz:

| o cliente mandou | o Obscurify recebe |
|---|---|
| `chat_template_kwargs.enable_thinking: false` | `reasoning_effort: "none"` |
| `chat_template_kwargs.enable_thinking: true` | `reasoning_effort: "low"` |
| nada | `reasoning_effort: "low"` |
| `reasoning_effort: "..."` | repassado como está |

O padrão (`low`) sai do mesmo pote de 2048 tokens do convidado — use
`medium`/`high` sabendo que a resposta final fica menor:

```bash
OBSC_REASONING_EFFORT=medium obsproxy start
```

No AndroidAssist basta ligar o **"Modo sem pensamento"** nas Configurações:
ligado → `reasoning_effort=none` (sem raciocínio), desligado → o modelo
pensa e o bloco aparece na conversa.

---

## Requisitos

- **Node.js 18+** (testado no Node v26 do Termux puro)
- Linux, macOS, Termux ou WSL

No Termux: `pkg install nodejs` — em outros lugares o instalador já cuida
(dispondo de `apt-get`, `brew` ou `pkg`).

---

## Instalação

```bash
git clone https://github.com/taboia872/ObscurifyProxy.git
cd ObscurifyProxy
bash install.sh
```

O instalador **detecta o ambiente** e se adapta sozinho:

| Ambiente Detectado | Onde instala | Como fica registrado |
|---|---|---|
| `termux` | `~/obscurify-proxy` (HOME do Termux) | script de boot do **Termux:Boot** (`~/.termux/boot/obscurify-proxy`) — sobe junto com o aparelho |
| `termux-proot` | `~/obscurify-proxy` (HOME do Termux) | avisa que o proxy morre com a sessão proot e recomenda instalar também no Termux puro |
| `linux` (com systemd) | `~/.obscurify-proxy` | serviço de usuário `obscurify-proxy.service` (`systemctl --user`) |
| `macos` | `~/.obscurify-proxy` | agente do **launchd** (`~/Library/LaunchAgents/local.obscurify-proxy.plist`) |
| `other` | `~/.obscurify-proxy` | sobe manualmente com `obsproxy start` |

Em todos os casos ele: instala os arquivos, cria o alias `obsproxy` no shell
(`~/.bashrc` ou `~/.zshrc`, conforme o seu `$SHELL`), sobe o proxy e roda o
teste de fumaça.

### Opções do instalador

```bash
bash install.sh              # instala, registra e sobe
bash install.sh --no-start   # instala sem subir
bash install.sh --uninstall  # remove tudo (serviço, boot, alias, arquivos)
```

Variáveis de ambiente:

| Variável | Para quê |
|---|---|
| `OBSPROXY_PORT` | Porta do proxy (padrão `8898`) |
| `OBSPROXY_DIR` | Onde instalar (padrão: o HOME do ambiente detectado) |
| `OBSPROXY_ENV` | Forçar o ambiente: `termux`, `termux-proot`, `linux`, `macos`, `other` |

### Opção manual (sem instalar nada)

```bash
git clone https://github.com/taboia872/ObscurifyProxy.git
cd ObscurifyProxy
node server.mjs
```

---

## Comandos

O script de controle é `obsproxy` (no Termux, via alias; nos scripts, o
caminho completo `~/obscurify-proxy/obsproxy`).

| Comando | O que faz |
|---|---|
| `obsproxy start` | Sobe o proxy (com watchdog: se o Node cair, volta sozinho) |
| `obsproxy stop` | Para o proxy e o watchdog |
| `obsproxy status` | Diz se está no ar (`127.0.0.1:8898`) |
| `obsproxy logs` | Últimas 30 linhas do log (`proxy.log`) |
| `obsproxy test` | Teste de ponta a ponta: catálogo + chat + status |

Variáveis de ambiente:

| Variável | Padrão | Para quê |
|---|---|---|
| `PORT` | `8898` | Porta do proxy |
| `HOST` | `127.0.0.1` | Interface de escuta (`0.0.0.0` expõe na rede) |
| `OBSPROXY_PORT` | `8898` | Porta usada pelo `obsproxy`/`watchdog.sh` |

---

## Usando

### AndroidAssist

1. Instale o APK (veja o [repositório do app](https://github.com/taboia872/AndroidAssist)).
2. No app: **Ajustes → Provedores → Obscurify (convidado)**.
   - URL base: `http://127.0.0.1:8898/v1`
   - Chave: **qualquer coisa** (o proxy ignora) — ou nenhuma, se o app permitir.
3. Escolha o modelo **DeepSeek: DeepSeek V4 Flash (convidado)**.

> O app roda no mesmo aparelho, então `127.0.0.1` do app é o mesmo
> `127.0.0.1` do Termux.

### Hermes

```bash
hermes chat -q "ola" --provider custom \
  --base-url http://127.0.0.1:8898/v1 \
  --model deepseek/deepseek-v4-flash --api-key dummy
```

Para deixar permanente, crie um alias no `~/.hermes/config.yaml`:

```yaml
model:
  aliases:
    obscurify:
      model: deepseek/deepseek-v4-flash
      provider: custom
      base_url: http://127.0.0.1:8898/v1
```

Depois use `/model obscurify` no chat.

### Python / qualquer cliente OpenAI

```python
from openai import OpenAI

client = OpenAI(base_url="http://127.0.0.1:8898/v1", api_key="dummy")
r = client.chat.completions.create(
    model="deepseek/deepseek-v4-flash",
    messages=[{"role": "user", "content": "ola"}],
)
print(r.choices[0].message.content)
```

### curl

```bash
curl http://127.0.0.1:8898/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"deepseek/deepseek-v4-flash","messages":[{"role":"user","content":"ola"}]}'
```

---

## Limites (do serviço convidado, não do proxy)

- **~30 mensagens por hora** por endereço de rede. O limite é por IP: no
  celular, o Termux e o app AndroidAssit compartilham a mesma cota.
- **2.048 tokens** por resposta.
- **Um modelo só**: `deepseek/deepseek-v4-flash`.
- Sem suporte a imagem (o modelo convidado é texto).
- A cota é compartilhada com o chat público do site.

Quando o limite estoura, o Obscurify responde `429` com o tempo restante até
a próxima janela.

---

## Notas e cautelas

- O endpoint `/anon` **não está documentado** no OpenAPI do Obscurify — é a
  superfície usada pelo chat sem login. O proxy fala com ele exatamente
  como o site fala.
- Os Termos de Uso do Obscurify proíbem contornar limites e revender acesso.
  Este proxy **não contorna nenhum limite**: ele respeita a cota do
  convidado (~30 msg/h) e é para uso pessoal.
- Se o Obscurify mudar a superfície do convidado, o proxy para de funcionar —
  nesse caso o `proxy.log` mostra o erro HTTP.
- O proxy **não guarda histórico nem prompts**: cada requisição é repassada
  e descartada.

---

## Licença

MIT.
