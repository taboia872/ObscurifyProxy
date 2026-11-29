#!/usr/bin/env node
// Obscurify Proxy — o endpoint CONVIDADO do Obscurify.ai (/anon) exposto como
// uma API OpenAI-compatible local.
//
// Por que existe: o endpoint /v1 oficial exige chave E saldo positivo (202
// "insufficient_quota" mesmo nos modelos de preco $0). O endpoint convidado
// /anon/chat/completions nao exige nada, mas nao e uma API OpenAI: nao tem
// catalogo (/models), aceita um unico modelo e devolve um fluxo proprio.
// Este proxy faz a traducao.
//
//   GET  /v1/models            -> catalogo OpenAI (1 modelo)
//   POST /v1/chat/completions  -> encaminha para /anon/chat/completions
//
// Sem chave, sem saldo, sem conta. Limites do serviço convidado: ~30 mensagens
// por hora por endereco de rede e respostas de ate 2048 tokens.
//
// O corpo e a resposta passam direto (streaming SSE incluido).

import http from 'node:http';
import https from 'node:https';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const HERE = path.dirname(fileURLToPath(import.meta.url));

const PORT = Number(process.env.PORT || 8898);
const HOST = process.env.HOST || '127.0.0.1';
const UPSTREAM_HOST = 'obscurify.ai';
const GUEST_PATH = '/anon/chat/completions';
// O convidado so pode usar este modelo; qualquer outro id vira este.
const GUEST_MODEL = 'deepseek/deepseek-v4-flash';
const GUEST_CONTEXT = 1048576;
// Esforco de raciocinio quando o cliente nao diz nada. 'low' porque o
// convidado corta a resposta em 2048 tokens (o raciocinio sai do mesmo
// pote). Pode trocar por 'medium'/'high' com OBSC_REASONING_EFFORT.
const DEFAULT_EFFORT = process.env.OBSC_REASONING_EFFORT || 'low';

const CATALOG = {
  object: 'list',
  data: [{
    id: GUEST_MODEL,
    object: 'model',
    owned_by: 'obscurify',
    name: 'DeepSeek: DeepSeek V4 Flash (convidado)',
    context_length: GUEST_CONTEXT,
    tools: true,
    images: false,
    available: true,
    pricing: { prompt: 0, completion: 0, image: 0, request: 0 }
  }]
};

function sendJson(res, code, obj) {
  const body = Buffer.from(JSON.stringify(obj));
  res.writeHead(code, { 'Content-Type': 'application/json', 'Content-Length': body.length });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on('data', c => chunks.push(c));
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

// Encaminha para o Obscurify preservando o streaming.
function forwardToUpstream(bodyBuf, res) {
  const opts = {
    hostname: UPSTREAM_HOST,
    path: GUEST_PATH,
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Content-Length': bodyBuf.length,
      'User-Agent': 'Mozilla/5.0'
    }
  };
  const up = https.request(opts, upstream => {
    res.writeHead(upstream.statusCode || 502, {
      'Content-Type': upstream.headers['content-type'] || 'application/json',
      'Cache-Control': 'no-store'
    });
    upstream.pipe(res);
  });
  up.on('error', e => {
    if (!res.headersSent) sendJson(res, 502, { error: { message: 'Obscurify: ' + e.message } });
    else res.end();
  });
  up.end(bodyBuf);
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://' + (req.headers.host || 'localhost'));
  const p = url.pathname.replace(/^\/+/, '/');

  if (req.method === 'GET' && (p === '/v1/models' || p === '/models')) {
    return sendJson(res, 200, CATALOG);
  }
  if (req.method === 'GET' && (p === '/_status' || p === '/health')) {
    return sendJson(res, 200, {
      ok: true,
      upstream: UPSTREAM_HOST + GUEST_PATH,
      model: GUEST_MODEL,
      reasoningEffort: DEFAULT_EFFORT,
      node: process.version,
      dir: HERE
    });
  }
  if (req.method === 'POST' && (p === '/v1/chat/completions' || p === '/chat/completions')) {
    let raw;
    try { raw = await readBody(req); }
    catch (e) { return sendJson(res, 400, { error: { message: 'corpo invalido: ' + e.message } }); }
    let body;
    try { body = JSON.parse(raw.toString('utf8') || '{}'); }
    catch { return sendJson(res, 400, { error: { message: 'JSON invalido' } }); }
    // O convidado so tem um modelo: qualquer outro id vira o convidado.
    body.model = GUEST_MODEL;
    body.stream = true; // o app sempre espera streaming

    // --- TRADUCAO DO PENSAMENTO (thinking) -------------------------------
    // O endpoint convidado so devolve raciocinio quando recebe
    // `reasoning_effort` (verificado: sem ele -> 0 frames; com 'low' -> o
    // bloco `delta.reasoning` aparece). Os clientes falam o dialeto do
    // llama.cpp (`chat_template_kwargs.enable_thinking`) ou nao dizem nada.
    // Aqui traduzimos para o dialeto do Obscurify:
    //     enable_thinking:false -> reasoning_effort 'none'
    //     enable_thinking:true  -> reasoning_effort 'low'
    //     ausente                -> reasoning_effort 'low' (com pensamento)
    // Se o cliente ja mandou reasoning_effort, respeitamos.
    if (!body.reasoning_effort) {
      const ctk = body.chat_template_kwargs;
      const thinkingOff = ctk && typeof ctk === 'object' && ctk.enable_thinking === false;
      body.reasoning_effort = thinkingOff ? 'none' : DEFAULT_EFFORT;
    }
    delete body.chat_template_kwargs; // o convidado nao entende esse campo
    return forwardToUpstream(Buffer.from(JSON.stringify(body)), res);
  }
  sendJson(res, 404, { error: { message: 'rota nao suportada: ' + p } });
});

server.listen(PORT, HOST, () => {
  console.log('obscurify-proxy em http://' + HOST + ':' + PORT + '/v1 (modelo: ' + GUEST_MODEL + ')');
});
